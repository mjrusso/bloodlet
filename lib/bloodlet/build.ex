defmodule Bloodlet.Build do
  @moduledoc false

  alias Bloodlet.{Glue, Header, Workspace}

  def run!(env, %{package: package, workspace: workspace}, nifs) do
    snapshot = Workspace.snapshot(workspace)
    prefix = String.replace(package, ".", "_")
    root = Path.join(Mix.Project.app_path(), "bloodlet")
    Mix.Sync.Lock.with_lock(root, &Workspace.make_output_dir!/0)
    {archive, header} = package!(root, snapshot, package, prefix, env)
    exports = Header.parse(File.read!(header))

    resolved =
      for nif <- nifs do
        case Header.resolve(exports, nif, package) do
          {:ok, resolved} -> resolved
          {:error, message} -> error!(env, nif.line, message)
        end
      end

    library =
      temporary_dir(root, fn dir ->
        source = Path.join(dir, "nif.c")
        File.write!(source, Glue.generate(env.module, prefix, resolved))
        library = Path.join(dir, "nif.so")
        link!(source, archive, library, env)
        install!(library, env.module)
      end)

    {library, snapshot.digest}
  end

  defp package!(root, snapshot, package, prefix, env) do
    blood =
      System.get_env("BLOODLET_BLOOD") || System.find_executable("blood") ||
        error!(
          env,
          env.line,
          "can't find blood on your PATH. Install it from https://blood-lang.org, or set BLOODLET_BLOOD to its path"
        )

    compiler =
      {blood, File.stat!(blood, time: :posix).mtime, :erlang.system_info(:system_architecture)}

    key =
      :crypto.hash(:sha256, :erlang.term_to_binary({snapshot.digest, package, compiler}))
      |> Base.encode16(case: :lower)

    dir = Path.join([root, "packages", key])
    archive = Path.join(dir, "lib#{prefix}.a")
    header = Path.join(dir, "#{prefix}.h")

    Mix.Sync.Lock.with_lock(dir, fn ->
      unless File.regular?(archive) and File.regular?(header) do
        build_package!(blood, package, prefix, snapshot, dir, env)
      end
    end)

    {archive, header}
  end

  defp build_package!(blood, package, prefix, snapshot, dir, env) do
    temporary_dir(Path.dirname(dir), fn stage ->
      copy = Workspace.write!(snapshot, Path.join(stage, "workspace"))
      output = Path.join(stage, "output")
      File.mkdir!(output)

      if File.regular?(Path.join(copy, "package.lock")),
        do: run_command!(blood, ["pkg", "fetch"], [cd: copy], env)

      header = Path.join(output, "#{prefix}.h")
      archive = Path.join(output, "lib#{prefix}.a")

      args =
        ~w[build #{package} --emit staticlib --rt-prefix #{prefix}] ++
          ["--emit-header", header, "-o", archive]

      run_command!(blood, args, [cd: copy], env)

      unless File.regular?(archive) and File.regular?(header),
        do:
          error!(
            env,
            env.line,
            "blood did not produce both the archive and header for #{package}"
          )

      if File.dir?(dir), do: File.rm_rf!(dir)
      File.rename!(output, dir)
    end)
  end

  defp temporary_dir(root, fun) do
    File.mkdir_p!(root)
    dir = Path.join(root, Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false))
    File.mkdir!(dir)

    try do
      fun.(dir)
    after
      File.rm_rf!(dir)
    end
  end

  # The name changes with the contents, because the BEAM doesn't load a second
  # library from the same path.
  defp install!(library, module) do
    contents = File.read!(library)
    hash = :sha256 |> :crypto.hash(contents) |> binary_part(0, 8) |> Base.encode16(case: :lower)
    name = "#{inspect(module)}-#{hash}.so"
    target = Path.join(Workspace.output_dir(), name)

    unless File.exists?(target) do
      temporary_dir(Workspace.output_dir(), fn dir ->
        tmp = Path.join(dir, name)
        File.write!(tmp, contents)
        File.rename!(tmp, target)
      end)
    end

    Path.join("priv/bloodlet", name)
  end

  defp link!(source, archive, output, env) do
    include = Path.join([:code.root_dir(), "usr", "include"])

    flags =
      case :os.type() do
        {:unix, :darwin} -> ~w[-undefined dynamic_lookup -Wl,-exported_symbol,_nif_init]
        _ -> ~w[-Wl,--exclude-libs,ALL]
      end

    args =
      ~w[-std=gnu11 -O2 -fPIC -shared] ++
        ["-I", include, "-I", Path.dirname(archive), source, archive] ++ flags

    run_command!(System.get_env("CC", "cc"), args ++ ["-lm", "-o", output], [], env)
  end

  defp run_command!(command, args, opts, env) do
    case System.cmd(command, args, [stderr_to_stdout: true] ++ opts) do
      {_log, 0} -> :ok
      {log, _status} -> error!(env, env.line, "#{Path.basename(command)} failed:\n\n#{log}")
    end
  rescue
    error in ErlangError ->
      error!(env, env.line, "can't run #{command}: #{inspect(error.original)}")
  end

  defp error!(env, line, message) do
    raise CompileError, file: env.file, line: line, description: message
  end
end
