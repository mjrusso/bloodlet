# Bloodlet Agent Instructions

These instructions apply throughout the Bloodlet repository.

## What Bloodlet is

Bloodlet builds NIFs that are written in Blood. For Blood programs in separate
processes, see [Bloodline](https://github.com/mjrusso/bloodline).

- `c_src/bloodlet.c` and the headers in `c_src/` implement the shared runtime.
  `lib/bloodlet/glue.ex` generates the wrappers for each module. When a C
  signature changes, update the `Nif` service in `blood/bloodlet/lib.blood`
  and the fixture in `scripts/abi.blood`. The ABI check in `scripts/check_abi.exs`
  compares the LLVM signatures emitted by Blood and Clang.
- Keep workspace discovery, hashing and staging in `lib/bloodlet/workspace.ex`
  consistent with `lib/bloodline/workspace.ex` in `mjrusso/bloodline`.
  Coordinate behavioral changes in both repositories. If the task covers only
  Bloodlet, describe the companion change for Bloodline separately.
- A NIF must not crash the BEAM or block a normal scheduler. Report runtime
  failures to the caller as Elixir exceptions. Preserve explicit error returns
  when the caller needs to recover ownership. Log asynchronous cleanup failures
  when there is no caller to notify.
- A change in any Blood package rebuilds every module that uses the
  workspace. Blood packages can use one another without declaring
  dependencies, so relying on `deps` alone can leave NIFs out of date.
- Keep the sample programs in `examples/` out of the Hex package and
  generated API docs. They are not part of the supported API.
- The terminal example changes how the whole BEAM handles `SIGCHLD`.
  The library must not do that.
- Keep the type tables in `README.md` and `lib/bloodlet.ex` identical.

## Working here

- Enter the development shell with `nix develop`, then run `just deps` on a
  fresh checkout.
- For prose-only changes, run `git diff --check`. Run `just docs` if the
  changes affect generated documentation.
- If you change runnable README examples, run `just test-readme`.
- For code, dependency or build changes, run `just ci` and fix every
  failure. `just --list` shows the separate steps.
- The tests call the functions in `test/native/`. `just test-readme` tests the
  code in the README, live reloading and a release.
- Blood is pre-alpha. `just update-blood` changes the pinned version everywhere
  and applies Blood's own migrations. Don't change the version by hand.
- Write a direct commit title. Include a body when the title and diff need
  additional context.
