defmodule Bloodlet do
  @moduledoc """
  Defines native implemented functions (NIFs) for Elixir in
  [Blood](https://blood-lang.org). A NIF runs inside the Erlang
  virtual machine (the BEAM).

  [Install Bloodlet](readme.html#installation), then follow [Your first NIF](readme.html#your-first-nif)
  to create a Blood workspace and package.
  To count occurrences of a byte in a binary, declare `count/2` in
  `lib/my_app/bytes.ex`.

  ```elixir
  defmodule MyApp.Bytes do
    use Bloodlet, otp_app: :my_app, package: "bytes"

    @spec count(binary(), byte()) :: non_neg_integer()
    defnif count(data, byte)
  end
  ```

  Implement `count` in `blood/bytes/lib.blood`. Prefix the export name with the
  package name and an underscore. Replace dots in package names with underscores
  and omit a trailing `?` or `!` from the Elixir function name.

  ```blood
  namespace bytes

  @export("bytes_count")
  pub fn count(data: [u8], byte: u8) -> u64 {
      let n = 0u64
      for b in data { if b == byte { n += 1 } }
      n
  }
  ```

  Compiling the module builds the Blood package. Bloodlet checks the export
  name, argument count and supported Blood types. It doesn't check optional
  Elixir `@spec` declarations against the Blood signature.

  > #### A NIF can crash the BEAM {: .warning}
  >
  > Bloodlet converts most Blood runtime errors, such as division by zero,
  > into `Bloodlet.TrapError` exceptions. A stack overflow or another fatal
  > native error can terminate the entire VM and every Elixir process running
  > in it. If you need process isolation, use
  > [Bloodline](https://github.com/mjrusso/bloodline).

  ## Options

    * `:otp_app` - the `:app` value from `mix.exs`. Required.
    * `:package` - the name of the Blood package. Required.
    * `:workspace` - the directory that contains `workspace.blood` (default: `"."`,
      the directory of `mix.exs`)

  ## Types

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

  Invalid argument types, out-of-range numbers and non-finite float results
  raise `ArgumentError`. For a float parameter, pass `1.0` instead of `1`.

  ### Terms

  Use `bloodlet.Env` to build binaries, lists, tuples, maps and other Elixir
  terms. Every NIF that accepts `bloodlet.Env` must return `bloodlet.Term`.
  Bloodlet supplies the environment automatically, so the Elixir caller
  passes only the list of numbers to `mean/1`.

  ```blood
  @export("stats_mean")
  pub fn mean(numbers: [f64], env: bloodlet.Env) -> bloodlet.Term needs { bloodlet.Nif } {
      if numbers.len() == 0 { return env.error(env.atom("empty")) }
      let sum = 0.0
      for n in numbers { sum += n }
      env.ok(env.float(sum / numbers.len().to_f64()))
  }
  ```

  | Function | Term |
  | --- | --- |
  | `env.int(i64)`, `env.uint(u64)` | integer |
  | `env.float(f64)` | float |
  | `env.bool(bool)` | boolean |
  | `env.nil()` | `nil` |
  | `env.atom(str)` | atom. Use a fixed set of names. The BEAM never frees atoms. |
  | `env.binary([u8])`, `env.str(str)` | binary |
  | `env.list([Term])`, `env.tuple([Term])` | list, tuple |
  | `env.map([(Term, Term)])` | map |
  | `env.ok(Term)`, `env.error(Term)` | `{:ok, term}`, `{:error, term}` |
  | `env.resource(value)` | reference to a [resource](#module-resources) |

  Use `return env.raise(message)` to raise `Bloodlet.Error`. Without `return`,
  Blood continues executing the function. A map with duplicate keys raises
  `ArgumentError`. Blood handles (`Env`, `Term` and `Resource`) are valid only
  during the current NIF call. Keep the Elixir reference to reuse a resource.

  ## Resources

  A resource stores a Blood value across NIF calls. `env.resource(value)` returns
  an Elixir reference. In this example, pass the reference from `new_total/0`
  to `add/2` to update a running total.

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

  Any Elixir process can read or modify a resource. Calls that share a resource
  run one at a time. If a normal NIF encounters a locked resource, Bloodlet
  retries the call on a dirty CPU scheduler. Choose an explicit dirty scheduler
  for [long calls](#module-long-calls).

    * Only the module and loaded native library that created a resource can
      use it. After a reload, a different library rejects old references with
      `ArgumentError`. Reloading the same library preserves them.
    * Passing the wrong value type to `with` raises `ArgumentError`. Trying to
      enter `with` twice on the same resource before the first call returns
      raises `Bloodlet.Error` and permanently prevents access to that value.
    * A trap inside `with` can leave a value partially modified. Bloodlet
      prevents further access and retains the allocation. Subsequent attempts
      to access the value raise `Bloodlet.Error`. Bloodlet also skips the
      resource's cleanup function, so files or sockets it owns can remain open.
    * Each loaded library supports up to 65,534 resources. A lost value
      occupies a slot until the VM exits.

  The BEAM releases a resource after garbage collection reclaims the last
  reference. An active notification registration also holds a reference.

  ### Custom cleanup

  If cleanup requires system calls, such as closing a file descriptor, use
  `env.resource_with(move value, drop)`. The second argument is a C function
  pointer. Export a Blood function that takes a `u64` box and returns nothing.
  Inside it, call `bloodlet.unbox<T>(box)` with the stored type. If it returns
  `.Some(value)`, you own the value and must release it.

  The [terminal example](https://github.com/mjrusso/bloodlet/blob/main/examples/terminal/blood/lib.blood)
  exports `drop_terminal` as `terminal_example_drop` and uses `@c_symbol` to
  obtain its address.

  ```blood
  extern service Symbols {
      @c_symbol("terminal_example_drop") fn drop_terminal() -> std.ffi.CFn<fn(u64) -> ()>;
  }
  ```

  The constructor declares `Symbols` in its `needs` clause and calls
  `env.resource_with(move t, Symbols.drop_terminal())`. On success, `.Ok(term)`
  contains the reference. A worker thread runs cleanup functions one at a time
  for each library. On failure, `.Err(value)` returns ownership to the caller,
  who must release the value.

  ### Waiting for files, sockets and PTYs

  Set the file descriptor to nonblocking mode. Pass the resource as an argument
  to the NIF and use the same descriptor for every registration on that resource.

  The first process to register owns the notifications for that resource.
  Until it stops notifications or exits, attempts by another process to
  register raise `ArgumentError`.

  Read until the operation would block, then call `env.notify_readable(resource, fd)`.
  When the descriptor becomes readable or the remote endpoint closes, the
  BEAM sends the following message to the calling Elixir process.

      {:select, resource, :undefined, :ready_input}

  For writes, call `env.notify_writable(resource, fd)` and handle `:ready_output`.
  Each registration delivers at most one notification. After handling the message,
  register again if the next read or write would block.

  Bloodlet retains the resource and keeps a duplicate of the file descriptor
  open until the registering process exits or a NIF calls `env.stop_notifying(resource)`.
  Call `stop_notifying` before closing the descriptor or transferring ownership
  to another process. See the
  [terminal example](https://github.com/mjrusso/bloodlet/tree/main/examples/terminal)
  for a complete read and write loop.

  ## Long calls

  A normal NIF occupies its scheduler until it returns. If a call can take
  more than about a millisecond, set `:schedule` in `defnif/2`. Use `:dirty_cpu`
  for computation and `:dirty_io` for blocking I/O.

  Dirty scheduler stacks default to 40 kilowords (320 KiB on a 64-bit VM).
  Deep recursion can overflow the stack and crash the VM. The `erl` flags
  `+sssdcpu` and `+sssdio` accept sizes in kilowords. For example,
  `+sssdcpu 128` requests a 1 MiB dirty CPU scheduler stack on a 64-bit VM.
  """

  alias Bloodlet.Build

  @options [:otp_app, :package, workspace: "."]
  @schedules [:normal, :dirty_cpu, :dirty_io]

  @doc false
  defmacro __using__(opts) do
    quote do
      import Bloodlet, only: [defnif: 1, defnif: 2]

      Module.register_attribute(__MODULE__, :bloodlet_nifs, accumulate: true)
      @bloodlet_options Bloodlet.__options__(unquote(opts))
      @before_compile Bloodlet
      @on_load :__bloodlet_load__
    end
  end

  @doc """
  Declares a NIF using a function name and argument variables. Omit the
  `bloodlet.Env` parameter from the Elixir declaration.

      defnif count(data, byte)
      defnif reverse(data), schedule: :dirty_cpu

  ## Options

    * `:schedule` - one of `:normal` (default), `:dirty_cpu` for computation
      or `:dirty_io` for blocking I/O. See [Long calls](#module-long-calls).
  """
  defmacro defnif(call, opts \\ []) do
    {name, args} = decompose!(call, __CALLER__)

    quote do
      @bloodlet_nifs %{
        name: unquote(name),
        arity: unquote(length(args)),
        schedule: Bloodlet.__schedule__(unquote(opts)),
        line: unquote(__CALLER__.line)
      }
      def unquote(name)(unquote_splicing(args)) do
        _ = unquote(args)
        :erlang.nif_error(:nif_not_loaded)
      end
    end
  end

  defp decompose!(call, caller) do
    with {name, args} <- Macro.decompose_call(call),
         true <-
           Enum.all?(args, &match?({arg, _, context} when is_atom(arg) and is_atom(context), &1)) do
      {name, args}
    else
      _ ->
        raise CompileError,
          file: caller.file,
          line: caller.line,
          description:
            "expected a function name and variables, got: defnif #{Macro.to_string(call)}"
    end
  end

  @doc false
  def __options__(opts) do
    opts = opts |> Keyword.validate!(@options) |> Map.new()

    for name <- [:otp_app, :package], not is_map_key(opts, name) do
      raise ArgumentError, "use Bloodlet needs the #{inspect(name)} option"
    end

    opts
  end

  @doc false
  def __schedule__(opts) do
    schedule = Keyword.validate!(opts, schedule: :normal)[:schedule]

    if schedule not in @schedules do
      raise ArgumentError,
            "unknown schedule #{inspect(schedule)}, expected one of #{inspect(@schedules)}"
    end

    schedule
  end

  @doc false
  defmacro __before_compile__(env) do
    opts = Module.get_attribute(env.module, :bloodlet_options)
    nifs = env.module |> Module.get_attribute(:bloodlet_nifs) |> Enum.reverse()
    {library, digest} = Build.run!(env, opts, nifs)
    built = Path.join(Mix.Project.app_path(), library)

    quote do
      @doc false
      def __mix_recompile__? do
        not File.exists?(unquote(built)) or
          Bloodlet.Workspace.digest(unquote(opts.workspace)) != unquote(digest)
      end

      defp __bloodlet_load__ do
        unquote(opts.otp_app)
        |> Application.app_dir(unquote(Path.rootname(library)))
        |> String.to_charlist()
        |> :erlang.load_nif(0)
      end
    end
  end
end
