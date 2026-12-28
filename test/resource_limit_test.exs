defmodule Bloodlet.ResourceLimitTest do
  # Exhausting the module's box table would break concurrent callers.
  use ExUnit.Case, async: false

  alias Bloodlet.TestNative

  test "resource slots are limited and reusable after collection" do
    for _ <- 1..2 do
      Task.async(fn ->
        held = for _ <- 1..40_000, do: allocate(200)

        assert_raise Bloodlet.Error, ~r/more than 65,534 resources/, fn ->
          for _ <- 1..30_000, do: TestNative.new_number(0)
        end

        assert Enum.all?(held, &is_reference/1)
      end)
      |> Task.await(10_000)
    end

    assert is_reference(allocate(200))
  end

  defp allocate(0), do: flunk("resource slots were not released")

  defp allocate(tries) do
    TestNative.new_number(0)
  rescue
    Bloodlet.Error ->
      Process.sleep(10)
      allocate(tries - 1)
  end
end
