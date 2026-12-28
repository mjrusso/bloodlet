defmodule Bloodlet.BuildTest do
  use ExUnit.Case, async: true

  @tag :tmp_dir
  test "two workspaces can have packages with the same name", %{tmp_dir: dir} do
    1..2
    |> Task.async_stream(&compile(&1, Path.join(dir, "#{&1}")), timeout: 60_000)
    |> Enum.each(fn {:ok, {number, module}} -> assert module.answer() == number end)
  end

  defp compile(number, workspace) do
    package = Path.join(workspace, "blood/same")
    File.mkdir_p!(package)
    File.write!(Path.join(workspace, "workspace.blood"), ~s(Workspace { members: ["blood/*"] }))

    File.write!(
      Path.join(package, "package.blood"),
      ~s(Package { name: "same", ffi: Ffi { symbols: ["same_*"] } })
    )

    File.write!(
      Path.join(package, "lib.blood"),
      ~s(namespace same\n@export("same_answer"\)\npub fn answer(\) -> i64 { #{number} }\n)
    )

    [{module, _}] =
      Code.compile_string("""
      defmodule Bloodlet.BuildTest.Same#{number} do
        use Bloodlet, otp_app: :bloodlet, package: "same", workspace: #{inspect(workspace)}
        defnif answer()
      end
      """)

    {number, module}
  end
end
