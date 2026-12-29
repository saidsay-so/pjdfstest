# AGENTS.md

Guidelines for AI coding agents working on this repository.

## Mandatory review policy — no vibecoding

This repository **does not accept unreviewed, agent-generated changes**. The
rules below are mandatory, take precedence over speed or convenience, and apply
to every modification that could end up in a pull request.

1. **The user reviews every change.** Every modification you make — even a
   single line — must be presented to the user as a reviewable diff before it
   can reach a PR. After applying edits, summarize exactly which files and
   sections changed, what each change does, and why. A task is not "done" until
   the user has reviewed and accepted the changes.
2. **You can never open a PR on your own.** Do not push, do not create
   branches, do not open or merge pull requests, do not commit unless the user
   explicitly asks for a commit. There is no exception to this rule. Commits
   and PRs are authored and owned by the user; your job is to produce small,
   reviewable working-tree changes.
3. **The user writes the PR message.** When you create changes, the user
   writes the PR title, message, and description themselves, in their own
   words, describing what the PR is about. Do not ghost-write the PR
   description as a substitute for the user's understanding — help the user
   understand the changes so they can describe them.
4. **The user must understand the changes.** The user has to be able to
   explain and understand what was changed and why. Your summary must make
   that possible: plain language, per-file rationale, POSIX/man-page citations.
   If the user cannot explain the changes, stop — clarify, simplify, or revert
   until they can. Never proceed with changes the user does not understand.
5. **Ask explicitly before proceeding with modifications.** Do not apply any
   modification until the user has explicitly approved the proposed plan.
   Present what you intend to change and why, and wait for a clear approval.
   Never make modifications "just in case", and never bundle unapproved
   changes with approved ones.
6. **Justify every hunk.** For each change, state which files change, what the
   change does, why it is needed (cite the POSIX spec, man pages, or repo
   conventions), and what could break. If you cannot justify a hunk, do not
   write it. No speculative "improvements", no unrelated refactors, no
   reformatting files you were not asked to touch.
7. **Gauge familiarity before large work.** Before any non-trivial change,
   establish whether the user is familiar with this repository — ask directly,
   or check the git history for prior contributions if available. If the user
   is **not** familiar:
   - do **not** make large modifications (new syscall suites, changes to the
     runner/macros/context/config infrastructure, refactors, dependency bumps,
     multi-file rewrites);
   - instead, propose a plan and let the user decide, or split the work into
     small, individually reviewable steps.
8. **First-time contributors: trivial changes only.** If the user has not
   contributed to this repository before, you may write **nothing beyond a
   trivial test or fix**:
   - *trivial* = adding one or two test cases to an existing syscall module, a
     small bug fix in an existing test, a documentation/comment typo fix;
   - *not allowed* = new modules or syscall suites, changes to `main.rs`,
     `macros.rs`, `context.rs`, `config.rs`, `build.rs`, or `Cargo.toml`,
     large refactors, or anything spanning many files.
   If the requested task exceeds this, say so explicitly and stop — do not
   expand scope on your own.
9. **Conservative default.** If you cannot determine the user's familiarity or
   contribution history, treat them as unfamiliar and a first-time contributor
   (rules 7 and 8 apply).
10. **Overrides.** If the user explicitly asks you to exceed these rules,
    restate the rule and the risk, and proceed only after explicit confirmation
    — and still never open a PR on your own initiative.

Workflow for every task: **propose the plan → ask for explicit approval →
apply minimal edits → show the diff with rationale → the user reviews again
and must be able to explain the changes → the user writes the commit message
and PR description in their own words → the user commits and opens the PR**.
The agent never opens the PR.

## Project overview

pjdfstest is a **POSIX file system compliance test suite**, rewritten in Rust
(Google Summer of Code 2022). It is *not* an application: it is a harness that
exercises file system implementations through syscalls and verifies POSIX-mandated
behavior (return values, `errno`, permission bits, umask interaction, timestamps,
ownership, links, etc.).

- **All Rust code lives in `rust/`** (crate `pjdfstest`, a single binary).
- The repository root still contains legacy artifacts from the original C
  implementation (`pjdfstest.c`, `configure.ac`, `Makefile.am`, travis config).
  Do not modify or extend these; the Rust rewrite supersedes them.
- `book/` contains the mdBook documentation — a valuable complementary source
  (see below).

## Repository layout

```text
pjdfstest/
├── rust/                  # The Rust crate (all development happens here)
│   ├── src/
│   │   ├── main.rs        # CLI + test runner (clap)
│   │   ├── macros.rs      # test_case! registration macro
│   │   ├── test.rs        # TestCase, TestFn, Guard, inventory collection
│   │   ├── context.rs     # TestContext / SerializedTestContext / FileType
│   │   ├── features.rs    # FileSystemFeature enum (opt-in FS features)
│   │   ├── flags.rs       # FileFlags (chflags-style flags)
│   │   ├── config.rs      # TOML config ([features], [settings], [dummy_auth])
│   │   ├── utils.rs       # syscall wrappers not provided by nix
│   │   └── tests/         # one module per syscall (chmod, open, link, ...)
│   │       ├── mod.rs     # module glue + timestamp assertion helpers
│   │       ├── errors/    # reusable errno test cases (ENOENT, ELOOP, ...)
│   │       ├── mksyscalls.rs  # shared builders for mk* syscall tests
│   │       └── nfsv4acl/  # NFSv4 ACL tests (macOS/FreeBSD only)
│   ├── build.rs           # cfg_aliases for OS-exclusive syscalls/features
│   └── pjdfstest.toml     # sample configuration file
├── book/src/              # mdBook source (test-declaration.md, tests-structure.md,
│                          # configuration-file.md, compatibility.md, ...)
└── (root)                 # legacy C implementation — do not touch
```

## Build, test, and lint commands

All commands run from `rust/`:

```bash
cargo build --all-targets        # debug build
cargo test                       # unit tests (e.g. macro tests in src/macros.rs)
cargo fmt --all --check          # CI enforces formatting
cargo clippy --all-targets --all-features
cargo doc --no-deps --all-features
cargo build --release
```

- **Linux builds require `libacl` dev packages** (Debian: `libacl1-dev`,
  Fedora: `libacl-devel`, Arch: `acl`) plus the `acl` runtime tools.
- **MSRV is Rust 1.74.0** (`Cargo.toml`, and the README states support for
  1.74.1+). Avoid newer std/compiler features; to verify old-toolchain builds,
  `Cargo.lock.msrv` pins downgradable dependency versions. Do not bump
  dependency versions without checking MSRV compatibility.
- CI additionally checks 32-bit targets (`i686-unknown-linux-gnu`,
  `i686-unknown-freebsd`) — keep code portable across 32/64-bit.

Running the suite itself against a file system (requires a mount point):

```bash
cargo run -- -c pjdfstest.toml -p /mnt chmod
```

## Architecture: how tests work

This is the most important part of the codebase to understand before editing.

### Test registration: `test_case!` + `inventory`

Test cases are **not** standard `#[test]` functions. They are plain functions
registered at compile time via the `crate::test_case!` macro, which submits an
`inventory::collect!`-ed `TestCase` struct. The runner (`main.rs`) iterates
registered cases, filters by name patterns, features, guards, and root
availability, then executes each one in its own temp directory, catching panics.

```rust
crate::test_case! {
    /// chmod updates ctime when it succeeds
    update_ctime => [Regular, Dir, Fifo, Block, Char, Socket]
}
fn update_ctime(ctx: &mut TestContext, f_type: FileType) { ... }
```

Macro parameter order (see `src/macros.rs` and `book/src/test-declaration.md`):
`doc comment`, name, [`serialized`], [`root`], [`FileSystemFeature::...`]*,
[`; guard_fn`]*, [`=> [FileType]*`].

### Test contexts

- `TestContext` — create files (`ctx.create(FileType)`), random path
  generation (`gen_path`), dummy users/groups, `nap()` sleep, auto-cleanup on
  drop. Use for tests that don't mutate process-global state.
- `SerializedTestContext` — additionally changes uid/gid/groups (`as_user`)
  and umask (`with_umask`). **Required** for any test touching process state;
  declare it with the `serialized` keyword.

### Test organization (`src/tests/`)

- One module per syscall (`chmod.rs`, `open.rs`, `link.rs`, ...), declared in
  `tests/mod.rs`.
- Within a syscall module: simple cases in the module file; complex aspects in
  submodules (e.g. `tests/nfsv4acl/`).
- Reusable **error test cases** live in `tests/errors/` (per-errno modules:
  `eexist`, `efault`, `eloop`, `enametoolong`, `enoent`, `enotdir`, `erofs`,
  `etxtbsy`, `exdev`). Syscall modules invoke them via macros, e.g.
  `enoent_comp_test_case!(chown, chown_wrapper)`. When adding a new syscall or
  aspect, reuse these rather than duplicating errno checks.
- Shared builders for `mk*` family syscalls: `tests/mksyscalls.rs`
  (`assert_perms_from_mode_and_umask`, `assert_uid_gid`).
- Timestamp assertions in `tests/mod.rs`: `assert_times_changed()`,
  `assert_times_unchanged()`, `assert_ctime_changed`, `assert_mtime_changed`,
  etc., built on the `TimeAssertion` builder with `ATIME`/`CTIME`/`MTIME` fields.
  Always call `ctx.nap()` between the two metadata reads (the builder does it) —
  timestamp granularity requires it.

### Syscall-specific conventions

- **Use `nix` (and `nix::libc`) for syscall invocations**, not `std::fs`,
  whenever the *syscall's* behavior is under test. `std::fs` shortcuts may not
  exercise the exact syscall path or flags (e.g. use `nix::fcntl::open`,
  `nix::sys::stat::utimensat`, `nix::unistd::{link, unlink, mkfifo, mknod}`).
- If `nix` lacks a syscall, add a small wrapper to `src/utils.rs` (see existing
  `chmod`, `lchmod`, `rmdir`, `rename`, `link`, `symlink`, `open` wrappers).
  Mark `unsafe` blocks with `// SAFETY:` comments, consistent with existing code.
- Test error paths by matching specific `Errno` variants:
  `assert!(matches!(res, Err(Errno::EPERM | Errno::EACCES)))`.
- File types are parameterized with the `FileType` enum (`Regular`, `Dir`,
  `Fifo`, `Block`, `Char`, `Socket`, `Symlink(Option<PathBuf>)`). Block/char
  file types automatically imply root privileges.

### Conditional compilation

- **OS-exclusive syscalls/features** use custom cfg aliases defined in
  `rust/build.rs` via `cfg_aliases!`: `chflags`, `lchmod`, `lchflags`,
  `file_flags`, `birthtime`. Add new aliases there (not raw `target_os`
  checks) when a syscall is missing on some platforms.
- **File-system capabilities** (not compile-time) are opt-in runtime features:
  extend the `FileSystemFeature` enum in `src/features.rs` (with a doc comment
  citing the reference documentation), then require them in `test_case!`.
  Users enable them in the TOML config `[features]` section.
- Platform-specific test modules (e.g. `nfsv4acl`) are gated with
  `#[cfg(any(target_os = "macos", target_os = "freebsd"))]` in `tests/mod.rs`.
- Dependencies are platform-scoped in `Cargo.toml` (`caps` for Linux, `jail`
  for FreeBSD); keep new deps similarly scoped if OS-specific.

### Configuration

`src/config.rs` parses the TOML config: `[features]` (opt-in FS features,
`file_flags`, `secondary_fs`), `[settings]` (`naptime`, `allow_remount`,
`expected_failures`), `[dummy_auth]` (user/group entries, default 2 entries).
Keep `#[serde(default)]` on new fields to preserve backward compatibility with
existing config files. `expected_failures` lists tests anticipated to fail on a
filesystem under development — a failing expected-failure test is itself an
error ("PASSED UNEXPECTEDLY").

## POSIX reference documentation

The authoritative behavioral contract for this project is **The Open Group
Base Specifications (POSIX)**:

- Current spec: <https://pubs.opengroup.org/onlinepubs/9699919799/>
- Legacy (still referenced in code): <https://pubs.opengroup.org/onlinepubs/007904975/>
- Key pages: functions (`functions/chmod.html`, `functions/open.html`,
  `functions/rename.html`, `functions/utimensat.html`, ...), headers
  (`sys/stat.html`), and volume/shell utilities.

Guidelines:

1. **POSIX defines the expected behavior, not the platform.** When writing or
   reviewing a test, consult the spec first: required return values, which
   `errno`s *may* be returned, timestamp update requirements ("shall mark for
   update"), umask semantics, and symlinks behavior.
2. Existing tests often **quote the POSIX text directly** in the `test_case!`
   doc comment (see `open.rs`, `mkfifo.rs`, `mknod.rs`). Follow this pattern —
   it doubles as user-facing documentation (`-v` mode) and grounds the test in
   the standard.
3. Platform-specific behavior that POSIX does not mandate (e.g. `rename`
   updating `st_ctime`) must be modeled as an **opt-in feature**
   (`FileSystemFeature::RenameCtime` is an example), never as a default
   assertion.
4. Man pages (FreeBSD, Linux) are useful for platform-exclusive features
   (`chflags`, `file_flags`) — existing code links them in `features.rs` doc
   comments. Cite them the same way. Read the man page in all circumstances,
   not only for platform-exclusive features, to avoid OS quirks.
5. When behavior is underspecified by POSIX (implementation-defined), prefer
   not asserting, or gate behind a feature/guard.

## Book as complementary documentation

`book/src/` is the mdBook source, published online. Consult it when changing
test infrastructure or user-facing behavior, and **update it when you change
documented behavior**:

- `book/src/test-declaration.md` — full `test_case!` reference (mirrors
  `src/macros.rs`).
- `book/src/tests-structure.md` — syscall module / aspect / test-case layout.
- `book/src/configuration-file.md` — TOML config reference.
- `book/src/cli-options.md`, `getting-started.md`, `compatibility.md`.

Build with `cd book && mdbook serve` (preview) or `./build.sh`.

## Conventions

- **Commit messages**: [Conventional Commits](https://www.conventionalcommits.org)
  (`feat:`, `fix:`, `test:`, `docs:`, `refactor:`, `chore:`, ...). See
  `CONTRIBUTING.md`. The user writes commits; the agent does not commit or push
  unless explicitly asked, and never opens a PR (see the review policy above).
- Test cases trace to the original C suite: keep the `// chmod/00.t:L58`-style
  provenance comments linking to the original test file when porting.
- **The Rust suite is not a strict port of the original C/Perl implementation**:
  tests already implemented in the Rust version are not present in the original
  C/Perl implementation. The legacy suite is therefore only a partial reference —
  do not search the original C/Perl code for tests that exist only in Rust, and
  do not assume a 1:1 mapping between the two. Ground new tests in POSIX and man
  pages rather than in the legacy implementation.
- New test cases must be registered via `crate::test_case!` with a doc comment;
  names become CLI filter patterns (`syscall::name::filetype`), so keep them
  descriptive and stable.
- Tests must be isolated: create files through `TestContext` (auto-cleanup),
  never touch paths outside the context temp dir, and use `ctx.nap()` rather
  than ad-hoc sleeps.
- Root-requiring tests need the `root` keyword (automatic for block/char types);
  user-switching tests need `serialized` + configured dummy auth entries.

## Common tasks

Every task below is subject to the review policy at the top of this file. Tasks
marked **large change** require a familiar user and explicit approval, and must
be broken into individually reviewable steps.

- **Add one or two test cases to an existing syscall module** (trivial): allowed
  for first-time contributors. Create/extend cases with `crate::test_case!`,
  reuse `tests/errors/` macros where applicable.
- **Add a new syscall test suite** (large change): create
  `rust/src/tests/<syscall>.rs`, declare `pub mod <syscall>;` in `tests/mod.rs`,
  write cases with `crate::test_case!`. Requires user familiarity + approval.
- **Add a new opt-in feature** (large change): extend `FileSystemFeature` in
  `src/features.rs` with a documented doc comment; tests reference it in
  `test_case!`; it then appears in `-l` output and the config `[features]`
  section automatically.
- **Add an OS-exclusive syscall** (large change): add a cfg alias in
  `rust/build.rs`, gate the code with `#[cfg(alias)]`, provide the
  implementation per platform.
- **Touching the runner** (`main.rs`) (large change): note `run_test_cases` is
  flagged with TODOs for refactoring; keep changes minimal there, and only with
  explicit approval.