defmodule Bloodlet.ExamplesTest do
  use ExUnit.Case, async: true

  alias Examples.{Diff, Highlight, Image, Terminal}

  test "diff makes patches" do
    assert Diff.unified("a\nb\n", "a\nc\n") == "--- old\n+++ new\n@@ -1,2 +1,2 @@\n a\n-b\n+c\n"
    assert Diff.unified("a\n", "a\n") == ""
  end

  test "highlight returns tokens for each line" do
    assert [first, second] = Highlight.tokens("fn main() {}\n// naïve", "rs")
    assert {:keyword, "fn"} in first
    assert [{:comment, "// naïve"}] = second
  end

  test "image makes thumbnails and rejects bad data" do
    assert {:ok, <<0x89, "PNG\r\n", 0x1A, "\n", _::64, 10::32, 5::32, _::binary>>} =
             Image.thumbnail(IO.iodata_to_binary(png(40, 20)), 10)

    assert {:error, message} = Image.thumbnail("not an image", 10)
    assert is_binary(message)
  end

  describe "terminal" do
    test "runs a command on a PTY" do
      {:ok, terminal} = Terminal.start_link("tty; stty size; exit 3", rows: 10, cols: 40)
      assert_receive {:terminal, ^terminal, {:exited, 3}}, 5_000
      assert Terminal.screen(terminal) =~ ~r"^/dev/\S+\n10 40"
      assert Terminal.resize(terminal, 80, 20) == :ok
      assert Terminal.write(terminal, "too late") == :ok
    end

    test "sends input, resizes, and makes HTML" do
      {:ok, terminal} = Terminal.start_link("read a; stty size; printf '\\033[31m%s' $a")
      assert Terminal.resize(terminal, 100, 30) == :ok
      Terminal.write(terminal, "hello\r")
      assert_receive {:terminal, ^terminal, {:exited, 0}}, 5_000
      assert Terminal.screen(terminal) =~ "30 100\nhello"
      assert Terminal.screen(terminal, :html) =~ ~r/<span[^>]*>hello/
    end

    test "responds to terminal cursor position queries" do
      command = ~S(stty raw -echo; printf 'ab\033[6n'; dd bs=1 count=6 2>/dev/null | od -c)
      {:ok, terminal} = Terminal.start_link(command)
      assert_receive {:terminal, ^terminal, {:exited, 0}}, 5_000
      assert Terminal.screen(terminal) =~ ~r/033\s+\[\s+1\s+;\s+3\s+R/
    end

    test "renders the final lines of large command output" do
      {:ok, terminal} = Terminal.start_link("seq 1 200000")
      assert_receive {:terminal, ^terminal, {:exited, 0}}, 20_000
      assert Terminal.screen(terminal) =~ "199999\n200000"
    end

    test "buffers input when the PTY would block" do
      # More than a PTY holds. The command reads none of it at first.
      line = String.duplicate("x", 99) <> "\n"
      command = "stty raw -echo; echo ready; sleep 0.5; head -c 1000000 | wc -c"
      {:ok, terminal} = Terminal.start_link(command)
      wait_until(fn -> Terminal.screen(terminal) =~ "ready" end)
      assert Terminal.write(terminal, String.duplicate(line, 10_000)) == :ok
      assert_receive {:terminal, ^terminal, {:exited, 0}}, 20_000
      assert Terminal.screen(terminal) =~ "1000000"
    end

    test "stops the command when the process ends" do
      {:ok, terminal} = Terminal.start_link("echo $$; exec sleep 1000")
      wait_until(fn -> Terminal.screen(terminal) =~ ~r/^\d+\n/ end)
      [pid] = Regex.run(~r/^\d+/, Terminal.screen(terminal))
      assert {_, 0} = System.cmd("kill", ["-0", pid], stderr_to_stdout: true)

      Process.unlink(terminal)
      Process.exit(terminal, :kill)

      wait_until(fn ->
        match?({_, 1}, System.cmd("kill", ["-0", pid], stderr_to_stdout: true))
      end)
    end

    test "reports the signal that terminated the command" do
      {:ok, terminal} = Terminal.start_link("kill -TERM $$")
      assert_receive {:terminal, ^terminal, {:signaled, 15}}, 5_000
    end
  end

  defp wait_until(fun, tries \\ 100) do
    cond do
      fun.() -> :ok
      tries == 0 -> flunk("timed out")
      true -> Process.sleep(50) && wait_until(fun, tries - 1)
    end
  end

  defp png(width, height) do
    row = [0, List.duplicate(<<200, 100, 50>>, width)]

    [
      <<0x89, "PNG\r\n", 0x1A, "\n">>,
      chunk("IHDR", <<width::32, height::32, 8, 2, 0, 0, 0>>),
      chunk("IDAT", :zlib.compress(List.duplicate(row, height))),
      chunk("IEND", "")
    ]
  end

  defp chunk(type, data) do
    <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32([type, data])::32>>
  end
end
