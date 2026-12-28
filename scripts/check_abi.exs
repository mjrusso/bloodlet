defmodule CheckABI do
  def run(dir) do
    File.cp_r!("blood/bloodlet", Path.join(dir, "bloodlet"))
    File.write!(Path.join(dir, "workspace.blood"), ~s(Workspace { members: ["bloodlet"] }))
    File.write!(Path.join(dir, "bloodlet/lib.blood"), File.read!("scripts/abi.blood"), [:append])
    compile!("blood", ~w[build bloodlet.main --emit ir -o ir], dir)

    include = Path.join([:code.root_dir(), "usr/include"])
    source = Path.expand("c_src/bloodlet.c")

    compile!(
      System.get_env("BLOODLET_CLANG", "clang"),
      ~w[-std=gnu11 -O0 -S -emit-llvm -I] ++ [include, source, "-o", "nif.ll"],
      dir
    )

    imports = signatures(Path.wildcard(Path.join(dir, "ir/*.ll")), "declare")
    exports = signatures([Path.join(dir, "nif.ll")], "define")

    symbols =
      Regex.scan(~r/= "(bloodlet_\w+)"/, File.read!("blood/bloodlet/lib.blood"))
      |> Enum.map(&List.last/1)

    unless imports == exports and Map.keys(imports) |> Enum.sort() == Enum.sort(symbols) and
             symbols != [] do
      raise "Bloodlet ABI mismatch\nservice: #{inspect(symbols)}\nBlood: #{inspect(imports)}\nC: #{inspect(exports)}"
    end
  end

  defp compile!(command, args, dir) do
    case System.cmd(command, args, cd: dir, stderr_to_stdout: true) do
      {_, 0} -> :ok
      {log, _} -> raise log
    end
  end

  defp signatures(files, kind) do
    for file <- files,
        line <- File.stream!(file),
        String.starts_with?(line, kind <> " "),
        [_, result, name, args] <- Regex.scan(~r/(\w+) @(bloodlet_\w+)\((.*)\)/, line),
        into: %{} do
      # Blood lowers Term to an opaque pointer. C checks its size against ERL_NIF_TERM.
      result = if result == "ptr" and kind == "declare", do: "i64", else: result
      types = for arg <- String.split(args, ",", trim: true), do: hd(String.split(arg))
      {name, {result, types}}
    end
  end
end

dir = Path.join(System.tmp_dir!(), "bloodlet-abi-#{System.pid()}")
File.mkdir!(dir)

try do
  CheckABI.run(dir)
after
  File.rm_rf!(dir)
end
