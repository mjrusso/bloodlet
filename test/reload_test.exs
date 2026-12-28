defmodule Bloodlet.ReloadTest do
  # Reloads a module that the other tests call.
  use ExUnit.Case, async: false

  alias Bloodlet.TestNative

  test "a module can be loaded again and purged" do
    number = TestNative.new_number(1)
    total = TestNative.new_number(0)

    for n <- 1..3 do
      # Exercise the old library on multiple scheduler threads before reloading it.
      1..100
      |> Task.async_stream(&TestNative.repeat("a", &1))
      |> Enum.each(fn {:ok, _} -> :ok end)

      :code.purge(TestNative)
      assert {:module, TestNative} = :code.load_file(TestNative)
      :code.purge(TestNative)
      assert TestNative.count("banana", ?a) == 3
      # The library is the same, so its resources still work.
      assert TestNative.move_number(number, total, 1) == {1 - n, n}
      assert_raise Bloodlet.TrapError, fn -> TestNative.divide(1, 0) end
    end
  end
end
