---
name: pjdfstest-test-writing
description: Write and verify POSIX filesystem syscall tests for the pjdfstest suite. Use when adding or modifying a test under rust/src/tests/, when grounding a test's expected behavior in the Open Group POSIX specification or man pages, or when building and running a specific test against a filesystem with the bundled run_test.sh script.
---

# Writing POSIX-compliant filesystem tests (pjdfstest)

This skill guides you through writing a correct, complete test for a syscall in
the `pjdfstest` suite, and then verifying that it actually runs. Follow the four
phases in order. **Do not skip Phase 1**: the POSIX spec and man pages are the
source of truth, not the platform you happen to be developing on.

## Phase 1 — Establish the source of truth

Before writing any assertion, determine what POSIX mandates for the syscall —
**and** what the operating system actually does. Consult both sources in every
case: POSIX defines the compliance contract, but man pages document the OS's
quirks (extra errnos, timestamp deviations, flag semantics) that would otherwise
surface as surprising test failures.

1. Identify the syscall and locate its spec page:
   - Open Group Base Specifications (current):
     <https://pubs.opengroup.org/onlinepubs/9699919799/>
   - Legacy spec (still cited in this repo's code):
     <https://pubs.opengroup.org/onlinepubs/007904975/>
   - Function pages live at `functions/<name>.html`
     (e.g. `functions/chmod.html`, `functions/open.html`,
     `functions/rename.html`, `functions/utimensat.html`, `functions/link.html`).
   - Header pages live at `headers/<header>.html` (e.g. `headers/sys/stat.html`).
2. **Always read the man page** for the syscall, not only for platform-exclusive
   features:
   - On the local system: `man 2 <syscall>` for kernel syscalls (`chmod`,
     `open`, `rename`, `utimensat`, ...) and `man 3 <syscall>` for library
     wrappers.
   - The suite runs on multiple OSes (Linux, FreeBSD, macOS, ...), so when the
     test will execute on another platform, also consult that platform's man
     pages (Linux man-pages project, FreeBSD/macOS man pages) for the same
     syscall.
   - Look specifically at:
     - **STANDARD / CONFORMING TO** — which POSIX version the implementation
       conforms to;
     - documented **deviations and quirks** — errnos beyond the POSIX list,
       timestamp update differences, umask handling, flag semantics;
     - behavior POSIX leaves implementation-defined, and what the OS chose.
3. Extract the behavioral contract from the spec. Focus on:
   - **Return value** on success (0 / pointer / fd) and on failure (-1).
   - **Errnos** POSIX says *may* be returned. Note which are mandatory vs.
     implementation-defined (the latter should not be asserted as universal).
   - **Timestamps**: does the syscall "shall mark <file> for update on change"
     for `st_atime` / `st_mtime` / `st_ctime`? Of the file *and* of the parent
     directory? Quote the exact sentence.
   - **umask** interaction (mainly the `mk*` family: `creat`, `open` with
     `O_CREAT`, `mkdir`, `mknod`, `mkfifo`).
   - **Symlink** behavior: does the syscall follow or not follow symlinks?
     (Compare the `*at`, `*l*`, and plain variants.)
   - **Ownership/permission** side effects (e.g. `chown` clearing S_ISGID/S_ISVTX
     when the caller lacks appropriate privileges).
4. Model each observed behavior according to its source:
   - POSIX-mandated → assert by default.
   - OS-specific behavior documented in a man page but not required by POSIX
     (e.g. some file systems update a file's `st_ctime` on `rename` — see
     `FileSystemFeature::RenameCtime` — or FreeBSD `chmod(2)` returning
     `EFTYPE` for the sticky bit on non-directories) → gate behind an opt-in
     `FileSystemFeature` or guard, never a default assertion.
   - Implementation-defined and undocumented → do not assert.
   - When relying on or documenting platform-exclusive behavior (`chflags`,
     file flags, `lchmod`, ...), cite the man page (FreeBSD `chflags(2)`,
     Linux `open(2)`, etc.) in the test's doc comment, as existing code does in
     `rust/src/features.rs`.

Write down the exact POSIX sentence(s) the test will enforce. **Quote them
verbatim in the `test_case!` doc comment** — this doubles as user-facing
documentation shown with `-v` and grounds the test in the standard.

## Phase 2 — Design for completeness

A test is complete when it covers the behaviors POSIX mandates for the aspect
under test. Work through this checklist:

- [ ] **Success path**: return value + the observable side effect (mode bits,
      link count, file contents, created inode, directory entry, ...).
- [ ] **Failure paths / errno**: each errno POSIX lists as possible for this
      aspect. Reuse the macros in `rust/src/tests/errors/` instead of
      re-implementing (Phase 3).
- [ ] **Timestamps**: use `assert_times_changed` / `assert_times_unchanged`
      (or `assert_ctime_changed`, `assert_mtime_changed`, ...) from
      `rust/src/tests/mod.rs`. The builder calls `ctx.nap()` between the two
      metadata reads — timestamp granularity requires it; do not remove it.
- [ ] **umask**: for `mk*` syscalls, assert the resulting permissions equal
      `mode & ~umask` (see the builders in `rust/src/tests/mksyscalls.rs`).
- [ ] **File types**: parameterize with `FileType` when the syscall applies to
      more than one type (`Regular`, `Dir`, `Fifo`, `Block`, `Char`, `Socket`,
      `Symlink(...)`). `Block`/`Char` automatically imply `root`.
- [ ] **Symlinks**: exercise through a symlink when the syscall may follow one.
- [ ] **Ownership/permissions**: if the test switches users or umask, it must be
      `serialized` and use `SerializedTestContext`.

If POSIX leaves behavior implementation-defined, **do not assert it**, or gate
it behind an opt-in `FileSystemFeature` / guard. Never assert platform behavior
as if it were POSIX-mandated (e.g. `rename` updating `st_ctime` is
platform-specific → `FileSystemFeature::RenameCtime`).

## Phase 3 — Write the test

Follow the existing patterns in `rust/src/tests/<syscall>.rs`.

### Registration

Every test function is registered with `crate::test_case!`. Parameter order:

```
doc comment, name, [serialized], [root], [FileSystemFeature::...]*, [; guard_fn]*, [=> [FileType]*]
```

```rust
// chmod/00.t:L58
crate::test_case! {
    /// chmod updates ctime when it succeeds
    update_ctime => [Regular, Dir, Fifo, Block, Char, Socket]
}
fn update_ctime(ctx: &mut TestContext, f_type: FileType) { ... }
```

Keep the `// <file>/<line>` provenance comment linking to the original C suite
when porting (see `CONTRIBUTING.md`). Test names become CLI filter patterns of
the form `syscall::name::filetype`, so keep them descriptive and stable.

### Context choice

- `TestContext` — for tests that do not mutate process-global state.
- `SerializedTestContext` + the `serialized` keyword — **required** for any test
  that changes uid/gid/groups (`ctx.as_user`) or umask (`ctx.with_umask`).

### Syscall invocation

- Use `nix` (and `nix::libc`) for the syscall under test, **not** `std::fs`.
  `std::fs` shortcuts may not exercise the exact syscall path or flags
  (e.g. `nix::fcntl::open`, `nix::sys::stat::utimensat`,
  `nix::unistd::{link, unlink, mkfifo, mknod}`).
- If `nix` lacks the syscall, add a small wrapper to `rust/src/utils.rs` and
  mark `unsafe` blocks with `// SAFETY:` comments (see the existing wrappers
  `chmod`, `lchmod`, `rmdir`, `rename`, `link`, `symlink`, `open`).
- Match errnos explicitly:
  `assert!(matches!(res, Err(Errno::EPERM | Errno::EACCES)));`

### Reuse the error test cases

For common errno aspects, invoke the macros in `rust/src/tests/errors/` rather
than duplicating checks:

```rust
enoent_comp_test_case!(chmod(~path, Mode::empty()));
eloop_comp_test_case!(chmod(~path, Mode::empty()));
enametoolong_path_test_case!(chmod(~path, Mode::empty()));
erofs_named_test_case!(chmod(~path, Mode::empty()));
```

### Conditional compilation

- OS-exclusive syscalls: add a cfg alias in `rust/build.rs` (`cfg_aliases!`)
  and gate with `#[cfg(alias)]` — not raw `target_os` checks. Existing aliases:
  `chflags`, `lchmod`, `lchflags`, `file_flags`, `birthtime`.
- Filesystem capabilities: extend `FileSystemFeature` in `rust/src/features.rs`
  with a documented doc comment, then require it in `test_case!`.
- Platform-specific modules: gate with `#[cfg(any(target_os = "macos",
  target_os = "freebsd"))]` in `rust/src/tests/mod.rs`.

## Phase 4 — Verify it executes

Use the bundled script to build the suite and run the specific test against a
filesystem. This is the "can the test be executed correctly?" gate — never
declare a test done without it.

```bash
.agents/skills/pjdfstest-test-writing/scripts/run_test.sh -p /mnt chmod::update_ctime
```

Run `scripts/run_test.sh --help` for all options. Typical invocations:

```bash
# Whole syscall module against a mount point
run_test.sh -p /mnt chmod

# One specific test (substring match), verbose, debug build
run_test.sh --debug -v -p /tmp/fs chmod::update_ctime::regular

# A test that needs a second filesystem
run_test.sh -p /mnt -s /mnt2 rename
```

Note on `-e/--exact`: the runner matches exact patterns against the *full*
module-path name (`pjdfstest::tests::<syscall>::<name>::<filetype>`), not the
short displayed name — so prefer substring patterns (the default), which match
the short `syscall::name::filetype` form.

Interpret the runner output:

- `ok` — the test passed.
- `FAILED` — a real failure; read the panic message and backtrace.
- `skipped` — check the printed reason: missing `root` privileges, a missing
  opt-in feature (enable it in the config `[features]`), or a failed guard.
- `PASSED UNEXPECTEDLY` — the test is listed in `expected_failures` but passed;
  remove it from the config's `expected_failures` list.
- `failed as expected` — the test is in `expected_failures` and failed, which is
  the intended state for a filesystem under development.

Before declaring the test done, confirm:

1. The test name actually appears in the run (a typo in the pattern matches
   nothing — test names are `syscall::name::filetype`; the summary line prints
   `N total`, so `0 total` means your pattern matched no registered test).
2. It is not `skipped` for a reason you did not intend.
3. `cargo fmt --all --check` and `cargo clippy --all-targets --all-features`
   pass from `rust/`.

Environment prerequisite (Linux): the harness resolves dummy auth users
(`nobody` and `tests`) at startup even for non-serialized tests; if they are
missing it exits with `error: <user>: no such user`. Create them (see
`README.md`) or pass a config (`-c`) with a `[dummy_auth]` section listing
existing user/group pairs.

## Quick reference

- Test declaration reference: `book/src/test-declaration.md`
- Suite layout: `book/src/tests-structure.md`
- Config reference: `book/src/configuration-file.md`
- Timestamp helpers: `rust/src/tests/mod.rs`
- Shared `mk*` builders: `rust/src/tests/mksyscalls.rs`
- Reusable errno cases: `rust/src/tests/errors/`
- Syscall wrappers: `rust/src/utils.rs`
- Opt-in features: `rust/src/features.rs`
- Run/verify script: `scripts/run_test.sh` (relative to this skill directory)
