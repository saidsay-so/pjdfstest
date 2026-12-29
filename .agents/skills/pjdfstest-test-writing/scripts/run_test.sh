#!/usr/bin/env bash
#
# Build pjdfstest and run a specific test (or test-name pattern) against a
# filesystem, to verify that a newly written or modified test executes correctly.
#
# This is the "can the test be executed correctly?" gate described in SKILL.md.
#
# Usage:
#   run_test.sh [options] <test-pattern> [<more-patterns>...]
#
# Options:
#   -p, --path PATH        Filesystem path to run against (default: current dir)
#   -c, --config FILE      Path to the TOML configuration file
#   -e, --exact            Match test names exactly (default: substring match)
#   -v, --verbose          Verbose output (descriptions, skip reasons)
#   -s, --secondary PATH   Secondary filesystem (for tests needing a second fs)
#       --debug            Build in debug mode (default: release)
#       --no-build         Skip the build step and run the existing binary
#       --repo PATH        Path to the pjdfstest repository (auto-detected)
#   -h, --help             Show this help and exit
#
# Examples:
#   run_test.sh -p /mnt chmod
#   run_test.sh --debug -e -v -p /tmp/fs chmod::update_ctime
#   run_test.sh -p /mnt -s /mnt2 rename
#
set -euo pipefail

usage() {
  cat <<'EOF'
Build pjdfstest and run a specific test (or test-name pattern) against a
filesystem.

Usage:
  run_test.sh [options] <test-pattern> [<more-patterns>...]

Options:
  -p, --path PATH        Filesystem path to run against (default: current dir)
  -c, --config FILE      Path to the TOML configuration file
  -e, --exact            Match test names exactly (default: substring match)
  -v, --verbose          Verbose output (descriptions, skip reasons)
  -s, --secondary PATH   Secondary filesystem (for tests needing a second fs)
      --debug            Build in debug mode (default: release)
      --no-build         Skip the build step and run the existing binary
      --repo PATH        Path to the pjdfstest repository (auto-detected)
  -h, --help             Show this help and exit

Test names are of the form  syscall::name  or  syscall::name::filetype
(e.g. chmod::update_ctime, chmod::update_ctime::regular). Patterns are matched
as substrings unless --exact is given.

Note: --exact matches against the full module-path name
(pjdfstest::tests::<syscall>::<name>::<filetype>), so prefer substring
patterns, which match the short displayed name.

Examples:
  run_test.sh -p /mnt chmod
  run_test.sh --debug -e -v -p /tmp/fs chmod::update_ctime
  run_test.sh -p /mnt -s /mnt2 rename
EOF
}

# --- locate the pjdfstest repository root -----------------------------------
# The script lives at <repo>/.agents/skills/pjdfstest-test-writing/scripts/.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

find_repo_root() {
  local dir="$1"
  while [ -n "$dir" ] && [ "$dir" != "/" ]; do
    if [ -f "$dir/rust/Cargo.toml" ]; then
      printf '%s\n' "$dir"
      return 0
    fi
    dir="$(dirname "$dir")"
  done
  return 1
}

# --- parse arguments ---------------------------------------------------------
PATH_UNDER_TEST="."
CONFIG_FILE=""
EXACT=""
VERBOSE=""
SECONDARY=""
BUILD_MODE="release"
DO_BUILD=1
REPO_OVERRIDE=""
PATTERNS=()

need_value() {
  # $1 = option name, $2 = remaining arg count
  if [ "$2" -lt 2 ]; then
    echo "run_test.sh: option '$1' requires a value." >&2
    exit 1
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    -p|--path)      need_value "$1" $#; PATH_UNDER_TEST="$2"; shift 2 ;;
    -c|--config)    need_value "$1" $#; CONFIG_FILE="$2"; shift 2 ;;
    -s|--secondary) need_value "$1" $#; SECONDARY="$2"; shift 2 ;;
    --repo)         need_value "$1" $#; REPO_OVERRIDE="$2"; shift 2 ;;
    -e|--exact)     EXACT=1; shift ;;
    -v|--verbose)   VERBOSE=1; shift ;;
    --debug)        BUILD_MODE="debug"; shift ;;
    --no-build)     DO_BUILD=0; shift ;;
    -h|--help)      usage; exit 0 ;;
    --)             shift; PATTERNS+=("$@"); break ;;
    -*)             echo "run_test.sh: unknown option: $1" >&2; usage >&2; exit 1 ;;
    *)              PATTERNS+=("$1"); shift ;;
  esac
done

if [ ${#PATTERNS[@]} -eq 0 ]; then
  echo "run_test.sh: no test pattern given." >&2
  usage >&2
  exit 1
fi

# --- resolve repo root -------------------------------------------------------
REPO_ROOT=""
if [ -n "$REPO_OVERRIDE" ]; then
  REPO_ROOT="$REPO_OVERRIDE"
else
  for start in "$SCRIPT_DIR" "$PWD"; do
    if REPO_ROOT="$(find_repo_root "$start")"; then
      break
    fi
  done
fi

if [ -z "$REPO_ROOT" ]; then
  echo "run_test.sh: could not locate pjdfstest repo root (no rust/Cargo.toml found)." >&2
  echo "Pass --repo PATH explicitly." >&2
  exit 1
fi

# --- build -------------------------------------------------------------------
if [ "$DO_BUILD" -eq 1 ]; then
  if [ "$(uname)" = "Linux" ]; then
    echo "note: Linux builds require libacl dev packages (libacl1-dev / libacl-devel / acl)" >&2
    echo "      and the 'acl' runtime tools." >&2
  fi
  echo "==> Building pjdfstest ($BUILD_MODE) in $REPO_ROOT/rust" >&2
  if [ "$BUILD_MODE" = "release" ]; then
    (cd "$REPO_ROOT/rust" && cargo build --release)
  else
    (cd "$REPO_ROOT/rust" && cargo build)
  fi
fi

# --- locate the binary -------------------------------------------------------
if [ "$BUILD_MODE" = "release" ]; then
  BIN="$REPO_ROOT/rust/target/release/pjdfstest"
else
  BIN="$REPO_ROOT/rust/target/debug/pjdfstest"
fi

if [ ! -x "$BIN" ]; then
  echo "run_test.sh: binary not found at $BIN." >&2
  echo "The build may have failed, or --no-build was used without a prior build." >&2
  exit 1
fi

# --- run ---------------------------------------------------------------------
RUN_ARGS=()
RUN_ARGS+=(-p "$PATH_UNDER_TEST")
[ -n "$CONFIG_FILE" ] && RUN_ARGS+=(-c "$CONFIG_FILE")
[ -n "$EXACT" ]       && RUN_ARGS+=(-e)
[ -n "$VERBOSE" ]     && RUN_ARGS+=(-v)
[ -n "$SECONDARY" ]   && RUN_ARGS+=(-s "$SECONDARY")
RUN_ARGS+=(-- "${PATTERNS[@]}")

echo "==> Running: $BIN ${RUN_ARGS[*]}" >&2
"$BIN" "${RUN_ARGS[@]}"