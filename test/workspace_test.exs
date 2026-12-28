defmodule Bloodlet.WorkspaceTest do
  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  defp names(dir, members, files) do
    for file <- files do
      path = Path.join(dir, file)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, "")
    end

    File.write!(Path.join(dir, "workspace.blood"), "Workspace { members: #{inspect(members)} }")
    dir |> Bloodlet.Workspace.sources() |> Enum.map(&elem(&1, 0)) |> Enum.sort()
  end

  test "sources are all the files of the members", %{tmp_dir: dir} do
    sources = [
      "blood/a/csrc/a.inc",
      "blood/a/lib.blood",
      "blood/a/vendor/lib/liba.a",
      "package.lock"
    ]

    assert names(dir, ["blood/*"], ["lib/a.ex", "deps/b/blood/b/lib.blood" | sources]) ==
             sources ++ ["workspace.blood"]

    assert "deps/b/blood/b/lib.blood" in names(dir, ["deps/b/blood/b"], [])
  end

  test "resolves dependencies outside the workspace through Mix", %{tmp_dir: dir} do
    assert "deps/credo/mix.exs" in names(dir, ["deps/credo"], [])
  end

  test "the digest changes with the names and contents of the sources", %{tmp_dir: dir} do
    names(dir, ["blood/*"], ["blood/a/lib.blood"])
    digest = Bloodlet.Workspace.digest(dir)
    assert Bloodlet.Workspace.digest(dir) == digest

    path = Path.join(dir, "blood/a/lib.blood")
    File.rename!(path, Path.join(dir, "blood/a/main.blood"))
    renamed = Bloodlet.Workspace.digest(dir)
    assert renamed != digest

    File.write!(Path.join(dir, "blood/a/main.blood"), "changed")
    assert Bloodlet.Workspace.digest(dir) not in [digest, renamed]
  end

  test "sources leave out what Mix builds", %{tmp_dir: dir} do
    built = ["_build/dev/a.blood", "deps/b/lib.blood", "priv/bloodlet/a"]
    assert names(dir, ["."], ["lib.blood" | built]) == ["lib.blood", "workspace.blood"]
  end

  test "ignores commented members and preserves the bytes it hashed", %{tmp_dir: dir} do
    File.mkdir_p!(Path.join(dir, "src"))
    path = Path.join(dir, "src/lib.blood")
    File.write!(path, "first")

    File.write!(Path.join(dir, "workspace.blood"), """
    // members: ["ignored"]
    Workspace { members: [
      // "ignored",
      "src", // ]
    ] }
    """)

    File.mkdir_p!(Path.join(dir, "ignored"))
    File.write!(Path.join(dir, "ignored/other.blood"), "")
    snapshot = Bloodlet.Workspace.snapshot(dir)
    File.write!(path, "second")
    copy = Bloodlet.Workspace.write!(snapshot, Path.join(dir, "copy"))
    assert File.read!(Path.join(copy, "src/lib.blood")) == "first"
    refute File.exists?(Path.join(copy, "ignored"))
    refute snapshot.digest == Bloodlet.Workspace.digest(dir)
  end

  test "refuses unsupported members instead of staging a partial workspace", %{tmp_dir: dir} do
    for members <- [~s(["src", other]), ~s(["../outside"]), ~s(["src" "more"])] do
      File.write!(Path.join(dir, "workspace.blood"), "Workspace { members: #{members} }")
      assert_raise ArgumentError, fn -> Bloodlet.Workspace.sources(dir) end
    end
  end
end
