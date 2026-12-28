# Prints a source file in color:
#
#     mix run examples/highlight/highlight.exs FILE

[file] = System.argv()
language = file |> Path.extname() |> String.trim_leading(".")

colors = %{
  keyword: :magenta,
  string: :green,
  comment: :light_black,
  number: :yellow,
  type: :cyan,
  function: :blue
}

for line <- Examples.Highlight.tokens(File.read!(file), language) do
  line
  |> Enum.map(fn {tone, text} -> [Map.get(colors, tone, :default_color), text] end)
  |> IO.ANSI.format()
  |> IO.puts()
end
