![Bloodlet](site/assets/bloodlet.png)

[![Hex][hex-badge]][hex] [![HexDocs][docs-badge]][docs]
[![BloodPkg](https://bloodpkg.org/badge/mjrusso/bloodlet.svg)](https://bloodpkg.org/pkg/mjrusso/bloodlet/)

# Bloodlet

Bloodlet lets you write functions in [Blood](https://blood-lang.org) and call them
directly from Elixir.

Declare a function with `defnif` in an Elixir module and write its implementation
in Blood. When you run `mix compile`, Bloodlet builds the Blood package and generates
the C code that connects it to Elixir.

The compiled function runs as a native implemented function (NIF) inside the Erlang
virtual machine (the BEAM). You call it like any other Elixir function.

**A NIF can crash the BEAM.** Bloodlet turns most Blood runtime errors, such as division
by zero, into Elixir exceptions. A stack overflow or another fatal native error can
terminate the VM and every Elixir process running in it.

If you need process isolation, [Bloodline](https://github.com/mjrusso/bloodline) runs
Blood programs in separate operating system processes.

## Installation

Bloodlet runs on Linux and macOS. Blood is still in pre-alpha, and Bloodlet supports
version 0.0.25. Other versions may work but are untested.

You need Elixir 1.20 or later, Erlang's development headers, a C compiler and
`blood` 0.0.25 on your `PATH`. If the compiler can't find `erl_nif.h`, install
the development headers for your version of Erlang/OTP.

Follow the [Blood installation instructions](https://github.com/anomalyco/blood#get-started),
then select the version below. If you use Nix, see
[Other installation options](#other-installation-options).

```sh
blood toolchain install 0.0.25
blood toolchain default 0.0.25
```

### Set up your Mix project

If you already have a Mix project, open the directory containing `mix.exs`.
To create a new project, run these commands.

```sh
mix new my_app
cd my_app
```

Add [Bloodlet](https://hex.pm/packages/bloodlet) to the list returned by `deps/0` in `mix.exs`.

```elixir
{:bloodlet, "~> 0.1.0"}
```

Fetch the dependencies from the project root.

```sh
mix deps.get
```

## Your first NIF

In this example, you'll write `MyApp.Bytes.count/2`, a function that counts how
often a byte occurs in a binary. We'll call the Blood package `bytes`.

Create the source directories in the root of [your Mix project](#set-up-your-mix-project).

```sh
mkdir -p blood/bytes lib/my_app
```

1. Create `workspace.blood` beside `mix.exs`. The workspace includes your packages under
   `blood/` and the Blood bindings that come with the Bloodlet dependency.

   ```blood
   Workspace { members: ["blood/*", "deps/bloodlet/blood/bloodlet"] }
   ```

2. Create `blood/bytes/package.blood`. The `allow_ffi` setting lets the Bloodlet dependency
   call C functions. The `symbols` pattern allows your package to export names beginning
   with `bytes_`.

   ```blood
   Package {
       name: "bytes"
       deps: [Dep { name: "bloodlet", allow_ffi: true }]
       ffi: Ffi { symbols: ["bytes_*"] }
   }
   ```

3. Create `blood/bytes/lib.blood`. The export name `bytes_count` combines the package
   name and the function name. Bloodlet passes the Elixir binary to Blood as a
   slice of bytes (`[u8]`) and the byte to count as an unsigned integer (`u8`).

   ```blood
   namespace bytes

   @export("bytes_count")
   pub fn count(data: [u8], byte: u8) -> u64 {
       let n = 0u64
       for b in data { if b == byte { n += 1 } }
       n
   }
   ```

4. Create `lib/my_app/bytes.ex`. In an existing project, replace `:my_app` with the
   `:app` value from `mix.exs` and `MyApp` with your module namespace. The `package`
   option must match the name in `package.blood`.

   ```elixir
   defmodule MyApp.Bytes do
     use Bloodlet, otp_app: :my_app, package: "bytes"

     @spec count(binary(), byte()) :: non_neg_integer()
     defnif count(data, byte)
   end
   ```

5. Run `iex -S mix` from the project root. Mix builds the NIF automatically.
   Try counting the three occurrences of `a` in `"banana"`. In Elixir, `?a` is the
   integer character code for `a` (97).

   ```elixir
   3 = MyApp.Bytes.count("banana", ?a)
   ```

Bloodlet checks the export name, argument count and supported Blood types.
It doesn't check optional Elixir `@spec` declarations against the Blood signature.
For large inputs, see [Errors and long-running functions](#errors-and-long-running-functions).

## Returning Elixir terms

A NIF can return an Elixir tuple such as `{:ok, 2.0}` or `{:error, :empty}`.
To try this, add a second package called `stats` to the same project.
The `blood/*` entry in `workspace.blood` already includes it.

Create the directory `blood/stats` and save this as `blood/stats/package.blood`.

```blood
Package {
    name: "stats"
    deps: [Dep { name: "bloodlet", allow_ffi: true }]
    ffi: Ffi { symbols: ["stats_*"] }
}
```

In `blood/stats/lib.blood`, calculate the mean of a list of floats. Use
`bloodlet.Env` to build the result. The clause `needs { bloodlet.Nif }` declares
that the function uses Bloodlet's NIF service.

```blood
namespace stats

@export("stats_mean")
pub fn mean(numbers: [f64], env: bloodlet.Env) -> bloodlet.Term needs { bloodlet.Nif } {
    if numbers.len() == 0 { return env.error(env.atom("empty")) }
    let sum = 0.0
    for n in numbers { sum += n }
    env.ok(env.float(sum / numbers.len().to_f64()))
}
```

Create `lib/my_app/stats.ex`. Bloodlet supplies `env` automatically, so the Elixir
function takes only the list of numbers.

```elixir
defmodule MyApp.Stats do
  use Bloodlet, otp_app: :my_app, package: "stats"

  @spec mean([float()]) :: {:ok, float()} | {:error, :empty}
  defnif mean(numbers)
end
```

Run `recompile()` in IEx or restart `iex -S mix`, then try both cases.

```elixir
{:ok, 2.0} = MyApp.Stats.mean([1.0, 3.0])
{:error, :empty} = MyApp.Stats.mean([])
```

## Errors and long-running functions

To raise an Elixir exception from Blood, use `return env.raise(message)`.
Without `return`, Blood continues executing the function. Append this function
to `blood/bytes/lib.blood`. It reverses the bytes in a binary and raises
`Bloodlet.Error` if the binary is empty.

```blood
@export("bytes_reverse")
pub fn reverse(data: [u8], env: bloodlet.Env) -> bloodlet.Term needs { bloodlet.Nif } {
    if data.len() == 0 { return env.raise("nothing to reverse") }
    let reversed: Vec<u8> = []
    for i in 0..data.len() { reversed.push(data[data.len() - 1 - i]) }
    env.binary(reversed)
}
```

Reversing a large binary can keep a BEAM scheduler busy for more than a millisecond.
Add the following declaration inside `MyApp.Bytes`, before the closing `end`.
The `:dirty_cpu` option runs the function on a separate scheduler for CPU-intensive work.

```elixir
@spec reverse(binary()) :: binary()
defnif reverse(data), schedule: :dirty_cpu
```

Recompile in IEx and try it with ASCII text. Reversing individual bytes can break
multibyte UTF-8 characters.

```elixir
"ananab" = MyApp.Bytes.reverse("banana")
```

Use `schedule: :dirty_cpu` for other computations that can take more than about a
millisecond, including `count` and `mean` on large inputs. For blocking I/O, use
`schedule: :dirty_io`. See the [scheduler options](https://hexdocs.pm/bloodlet/Bloodlet.html#defnif/2).

### Other errors

- Invalid argument types, out-of-range numbers and non-finite float results raise
  `ArgumentError`. For a float parameter, pass `1.0` instead of `1`.
- A Blood runtime failure is called a *trap*. Most traps raise `Bloodlet.TrapError` with the
  source file and line number. A trap can leak memory allocated during the call.

## Keeping values between calls

Use a resource to keep a running total across NIF calls. Save the Elixir reference that
`new_total/0` returns and pass it to `add/2` each time you update the total.
The Blood `Resource` handle is valid only during the current call.

Append these definitions to `blood/stats/lib.blood` from [Returning Elixir terms](#returning-elixir-terms).

```blood
pub struct Total { sum: f64 }

@export("stats_new_total")
pub fn new_total(env: bloodlet.Env) -> bloodlet.Term needs { bloodlet.Nif } {
    env.resource(Total { sum: 0.0 })
}

@export("stats_add")
pub fn add(total: bloodlet.Resource, n: f64) -> f64 needs { bloodlet.Nif } {
    total.with(|mut t: Total| -> f64 { t.sum += n; t.sum })
}
```

Create `lib/my_app/total.ex` in the same project.

```elixir
defmodule MyApp.Total do
  use Bloodlet, otp_app: :my_app, package: "stats"

  @spec new_total() :: reference()
  defnif new_total()

  @spec add(reference(), float()) :: float()
  defnif add(total, n)
end
```

Run `recompile()` in IEx or restart `iex -S mix`. Both calls below update the same total.

```elixir
total = MyApp.Total.new_total()
1.5 = MyApp.Total.add(total, 1.5)
4.0 = MyApp.Total.add(total, 2.5)
```

Any Elixir process can access the resource. Calls that share a resource run one at a time.
A trap inside `with` can leave the value partially modified. Later attempts to access the value
raise `Bloodlet.Error`.

The reference belongs to the module and native library that created it. Loading a different
version of the library invalidates old references for new calls. The BEAM normally releases
the resource after garbage collection reclaims the last reference. See
[resource lifetimes and limits](https://hexdocs.pm/bloodlet/Bloodlet.html#module-resources).

A NIF can ask the BEAM to send a message when a file, socket or pseudoterminal (PTY) is ready
to read or write. An active registration keeps the resource alive.
See [Waiting for files, sockets and
PTYs](https://hexdocs.pm/bloodlet/Bloodlet.html#module-waiting-for-files-sockets-and-ptys).

## Supported types and limitations

| Blood type | Elixir type | Supported as |
| --- | --- | --- |
| `i8` through `i64`, `u8` through `u64` | integer | Argument or result |
| `f32`, `f64` | float | Argument or result |
| `bool` | boolean | Argument or result |
| `[u8]` | binary | Argument |
| Other numeric and boolean slices, such as `[i32]`, `[f64]` or `[bool]` | list | Argument |
| `bloodlet.Resource` | resource reference | Argument |
| `bloodlet.Term` | any Elixir term | Result |
| No return value | `:ok` | Result |

Use `bloodlet.Env` to build binaries, lists, tuples, maps and other Elixir terms.
Every NIF that accepts `bloodlet.Env` must return `bloodlet.Term`. Bloodlet supplies
the environment automatically. See the
[term constructors](https://hexdocs.pm/bloodlet/Bloodlet.html#module-terms) and the
[resource example](#keeping-values-between-calls).

Bloodlet doesn't accept maps, tuples, arbitrary atoms or lists of binaries as arguments.
It doesn't support sending messages from Blood threads, loading precompiled libraries or
running on Windows. The linker command has no option for adding extra system libraries.

## Examples

These are samples to copy from, not part of the API. To run them, clone this
repository, then run `nix develop` and `just deps`.

| Example | What you can do |
| --- | --- |
| [diff](https://github.com/mjrusso/bloodlet/tree/main/examples/diff) | compare two files and return a patch as a binary |
| [highlight](https://github.com/mjrusso/bloodlet/tree/main/examples/highlight) | highlight source code and return nested terms |
| [image](https://github.com/mjrusso/bloodlet/tree/main/examples/image) | generate a thumbnail and return `{:ok, value}` or `{:error, reason}` |
| [terminal](https://github.com/mjrusso/bloodlet/tree/main/examples/terminal) | run a terminal emulator with PTY notifications and resource cleanup |

```sh
mix run examples/terminal/terminal.exs 'ls --color=always; tty; stty size'
```

The terminal example changes how the entire BEAM handles `SIGCHLD` so it can retrieve child
process exit statuses. For an application, consider
[`Bloodline.Terminal`](https://github.com/mjrusso/bloodline). It runs the terminal emulator in
a separate process so a native crash there won't terminate the BEAM.

## Project configuration

### Other installation options

**Local checkout.** If you have a `bloodlet/` checkout beside `my_app/`, replace
the Hex dependency with `{:bloodlet, path: "../bloodlet"}`.
Keep `deps/bloodlet/blood/bloodlet` in your workspace. Bloodlet resolves it
through Mix.

**Nix.** On Linux (x86-64 or ARM64) and Macs with Apple silicon, you can get the
required Blood version from Bloodlet's flake.

```sh
nix shell github:mjrusso/bloodlet/v0.1.0#blood
```

From a local checkout, run `nix shell .#blood` in the repository root.

In your own flake, add `github:mjrusso/bloodlet/v0.1.0`
as the `bloodlet` input and `bloodlet.packages.${system}.blood` to your development
shell's `packages` list.

### Workspaces and builds

- In `workspace.blood`, list only the directories that contain Blood packages, as `"blood/*"` does.
  Use one `members` list of quoted, relative paths or globs without escapes or `..` segments.
  A change in any member rebuilds all modules that use the workspace. Listing `"."` also
  includes unrelated project files. Bloodlet skips `_build/`, `priv/bloodlet/` and dependencies
  under `deps/`. List dependencies explicitly to include them.
- `mix compile` puts the compiled NIFs in `priv/bloodlet/` in the build directory. If your project
  has a `priv/` directory, Mix symlinks the build's `priv/` to your project's `priv/`.
  Add `/priv/bloodlet/` to `.gitignore` in that case.
  Each build keeps older libraries because another environment can still load them.
  To reclaim space, stop the applications, run `mix clean` for every build that shares the
  directory, then remove the generated `priv/bloodlet/` directory.
- If your Blood code uses packages from outside the workspace, run `blood pkg lock` and commit
  `package.lock`.
- To use a different Blood executable or C compiler, set `BLOODLET_BLOOD` or `CC` to its path.

### Export names

Prefix each exported name with the package name and an underscore. Replace dots in
package names with underscores and omit a trailing `?` or `!` from the Elixir function
name. For example, `defnif valid?(data)` in the `bytes` package calls `bytes_valid`.

### Publishing a library

To publish a library that includes Blood NIFs, add `blood`, `workspace.blood` and, if you have
one, `package.lock` to `:files` in the package settings in `mix.exs`. People who use the library
also need `blood` and a C compiler.

## Development

```sh
nix develop
just deps
just ci
```

`just update-blood` selects the latest Blood release packaged by
[blood-nix](https://github.com/grisetio/blood-nix) and runs Blood's migrations.
A GitHub Actions workflow runs it daily and opens a pull request for each new version.
If the checks fail after migration, review the API changes linked from the pull request
and update the affected calls.

To publish a new version, follow the
[release steps](https://github.com/mjrusso/bloodlet/blob/main/RELEASING.md).

## License

Bloodlet is licensed under the [Apache License 2.0](LICENSE).

Copyright (c) 2026, [Michael Russo](https://mjrusso.com).

[hex-badge]: https://img.shields.io/hexpm/v/bloodlet.svg
[hex]: https://hex.pm/packages/bloodlet
[docs-badge]: https://img.shields.io/badge/HexDocs-docs-blue.svg
[docs]: https://hexdocs.pm/bloodlet
