# Makes a PNG thumbnail of a PNG, JPEG, GIF or WebP image:
#
#     mix run examples/image/image.exs INPUT OUTPUT.png [WIDTH]

{input, output, width} =
  case System.argv() do
    [input, output] -> {input, output, 200}
    [input, output, width] -> {input, output, String.to_integer(width)}
  end

case Examples.Image.thumbnail(File.read!(input), width) do
  {:ok, png} ->
    File.write!(output, png)
    IO.puts("Wrote #{output} (#{byte_size(png)} bytes)")

  {:error, message} ->
    IO.puts("Failed: #{message}")
end
