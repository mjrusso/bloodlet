defmodule Bloodlet.TestNative do
  @moduledoc false
  use Bloodlet, otp_app: :bloodlet, package: "sample.native"

  defnif count(data, byte)
  defnif divide(a, b)
  defnif add_i8(a, b)
  defnif same_u64(n)
  defnif half(x)
  defnif half_f32(x)
  defnif invert(value)
  defnif nothing()
  defnif repeat(data, times), schedule: :dirty_cpu
  defnif check_even(n)
  defnif even?(n)
  defnif sum(numbers)
  defnif sums(a, b, c, d, e, f, g, h, i, j)
  defnif describe(data)
  defnif fail(how)
  defnif reciprocal(x)
  defnif new_words()
  defnif add_word(words, word, times)
  defnif words(words)
  defnif new_number(n)
  defnif move_number(from, to, amount)
  defnif use_twice(number)
  defnif watch(number, fd)
  defnif unwatch(number)
end
