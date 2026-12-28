# Compares two files:
#
#     mix run examples/diff/diff.exs OLD NEW

[old, new] = System.argv()
IO.binwrite(Examples.Diff.unified(File.read!(old), File.read!(new)))
