# Runs a shell command in a terminal, and prints its screen when it ends:
#
#     mix run examples/terminal/terminal.exs 'ls --color=always; tty; stty size'

[command] = System.argv()
{:ok, terminal} = Examples.Terminal.start_link(command)

receive do
  {:terminal, ^terminal, status} ->
    terminal |> Examples.Terminal.screen() |> String.trim_trailing() |> IO.puts()
    IO.puts("Status: #{inspect(status)}")
end
