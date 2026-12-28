defmodule BloodletTest do
  use ExUnit.Case, async: true

  alias Bloodlet.TestNative

  describe "arguments and results" do
    test "integers" do
      assert TestNative.divide(-7, 2) == -3
      assert TestNative.add_i8(-128, 127) == -1
      assert TestNative.same_u64(0xFFFFFFFFFFFFFFFF) == 0xFFFFFFFFFFFFFFFF
    end

    test "floats and booleans" do
      assert TestNative.half(3.0) == 1.5
      assert TestNative.half_f32(3.0) == 1.5
      assert TestNative.invert(true) == false
      assert TestNative.invert(false) == true
    end

    test "a function with no return value returns :ok" do
      assert TestNative.nothing() == :ok
    end

    test "binaries" do
      assert TestNative.count("banana", ?a) == 3
      assert TestNative.count("", ?a) == 0
      assert TestNative.count(binary_part("banana", 1, 2), ?a) == 1
      assert TestNative.repeat("ab", 3) == "ababab"
      assert TestNative.repeat("", 3) == ""

      data = :crypto.strong_rand_bytes(3_000_000)
      assert TestNative.repeat(data, 2) == data <> data
    end

    test "lists" do
      assert TestNative.sum([]) == 0.0
      assert TestNative.sum(List.duplicate(0.5, 100_000)) == 50_000.0

      max = 0xFFFFFFFFFFFFFFFF

      assert {-3, ^max, 4.0, 2} =
               TestNative.sums(
                 [-128, 127],
                 [-1],
                 [-2],
                 [1],
                 [1],
                 [2],
                 [max - 3],
                 [1.5],
                 [2.5],
                 [true, false, true]
               )
    end

    test "terms" do
      assert TestNative.describe("") == {:error, :empty}

      assert TestNative.describe("abc") ==
               {:ok,
                %{:bytes => ~c"abc", :copy => "abc", "naïve" => {true, false, nil}, :é => []}}

      data = :crypto.strong_rand_bytes(100_000)
      assert {:ok, %{bytes: bytes, copy: ^data}} = TestNative.describe(data)
      assert :binary.list_to_bin(bytes) == data
    end

    test "a name that ends in ?" do
      assert TestNative.even?(2)
      refute TestNative.even?(3)
    end

    test "rejects invalid argument types and out-of-range numbers" do
      for call <- [
            fn -> TestNative.divide(1.0, 2) end,
            fn -> TestNative.divide(0x8000000000000000, 2) end,
            fn -> TestNative.add_i8(128, 0) end,
            fn -> TestNative.add_i8(-129, 0) end,
            fn -> TestNative.count("a", 256) end,
            fn -> TestNative.count("a", -1) end,
            fn -> TestNative.count(~c"a", ?a) end,
            fn -> TestNative.same_u64(-1) end,
            fn -> TestNative.half(1) end,
            fn -> TestNative.half_f32(1.0e300) end,
            fn -> TestNative.sum([1.0, 2]) end,
            fn -> TestNative.sum([1.0 | 2.0]) end,
            fn -> TestNative.sum(<<1.0::float>>) end,
            fn -> TestNative.sums([128], [], [], [], [], [], [], [], [], []) end,
            fn -> TestNative.invert(nil) end
          ] do
        assert_raise ArgumentError, call
      end
    end
  end

  describe "errors" do
    test "a trap does not affect subsequent calls" do
      error = assert_raise Bloodlet.TrapError, fn -> TestNative.divide(1, 0) end
      assert error.message =~ ~r/^division_by_zero .* at test\/native\/lib.blood:\d+$/
      assert TestNative.divide(4, 2) == 2
      assert_raise Bloodlet.TrapError, fn -> TestNative.add_i8(100, 100) end
    end

    test "env.raise raises Bloodlet.Error" do
      assert TestNative.check_even(2) == "2 is even"
      assert_raise Bloodlet.Error, "3 is odd, naïvely", fn -> TestNative.check_even(3) end
    end

    test "term construction errors propagate to Elixir" do
      assert_raise Bloodlet.Error, "no", fn -> TestNative.fail(0) end
      assert_raise ArgumentError, ~r/same key twice/, fn -> TestNative.fail(1) end
      assert_raise ArgumentError, ~r/floats must be finite/, fn -> TestNative.fail(2) end
      assert_raise ArgumentError, ~r/longer than 255/, fn -> TestNative.fail(3) end
      assert_raise Bloodlet.TrapError, fn -> TestNative.fail(4) end
      assert TestNative.fail(5) == 1
    end

    test "rejects non-finite float results" do
      assert TestNative.reciprocal(2.0) == 0.5
      assert_raise ArgumentError, ~r/infinity or NaN/, fn -> TestNative.reciprocal(0.0) end
    end
  end

  describe "resources" do
    test "keep a value between calls" do
      words = TestNative.new_words()
      assert is_reference(words)
      assert TestNative.add_word(words, "a", 2) == 2
      assert TestNative.add_word(words, "b", 1) == 1
      assert TestNative.add_word(words, "a", 3) == 5
      assert TestNative.words(words) == %{"a" => 5, "b" => 1}
      assert TestNative.words(TestNative.new_words()) == %{}
    end

    test "can be used by many processes" do
      words = TestNative.new_words()

      1..20_000
      |> Task.async_stream(fn _ -> TestNative.add_word(words, "a", 1) end, max_concurrency: 64)
      |> Enum.each(fn {:ok, _} -> :ok end)

      assert TestNative.words(words) == %{"a" => 20_000}
    end

    test "concurrent calls can lock the same resources in opposite orders" do
      a = TestNative.new_number(0)
      b = TestNative.new_number(0)

      1..20_000
      |> Task.async_stream(
        fn
          n when rem(n, 2) == 0 -> TestNative.move_number(a, b, 1)
          _ -> TestNative.move_number(b, a, 1)
        end,
        max_concurrency: 64
      )
      |> Enum.each(fn {:ok, _} -> :ok end)

      assert TestNative.move_number(a, b, 0) == {0, 0}
      assert TestNative.move_number(a, b, 3) == {-3, 3}
    end

    test "a type mismatch leaves the resource usable" do
      number = TestNative.new_number(1)
      assert_raise ArgumentError, ~r/resource type mismatch/, fn -> TestNative.words(number) end
      assert TestNative.move_number(number, TestNative.new_number(0), 1) == {0, 1}
      assert_raise ArgumentError, fn -> TestNative.words(make_ref()) end
      assert_raise ArgumentError, fn -> TestNative.words(nil) end
    end

    test "a trap in Resource.with prevents subsequent access" do
      words = TestNative.new_words()
      assert_raise Bloodlet.TrapError, fn -> TestNative.add_word(words, "a", 0) end

      for _ <- 1..2 do
        assert_raise Bloodlet.Error, ~r/resource unavailable/, fn -> TestNative.words(words) end
      end
    end

    test "nested access makes the resource unavailable to later calls" do
      number = TestNative.new_number(1)
      other = TestNative.new_number(1)
      assert_raise Bloodlet.Error, ~r/cannot nest/, fn -> TestNative.use_twice(number) end

      assert_raise Bloodlet.Error, ~r/resource unavailable/, fn ->
        TestNative.move_number(number, other, 1)
      end

      assert TestNative.move_number(other, other, 1) == {0, 1}
    end
  end

  test "many processes can call at once" do
    1..20_000
    |> Task.async_stream(
      fn
        n when rem(n, 3) == 0 ->
          assert_raise Bloodlet.TrapError, fn -> TestNative.divide(n, 0) end

        n when rem(n, 3) == 1 ->
          assert TestNative.divide(n, 1) == n

        n ->
          assert TestNative.repeat("#{n}", 2) == "#{n}#{n}"
      end,
      max_concurrency: 64,
      ordered: false
    )
    |> Enum.each(fn {:ok, _} -> :ok end)
  end

  test ":schedule sets the flags that the BEAM reads" do
    nif = %{name: :f, arity: 0, symbol: "a_f", args: [], result: :void}

    for {schedule, flag} <- [
          normal: "0",
          dirty_cpu: "ERL_NIF_DIRTY_JOB_CPU_BOUND",
          dirty_io: "ERL_NIF_DIRTY_JOB_IO_BOUND"
        ] do
      glue = Bloodlet.Glue.generate(A, "a", [Map.put(nif, :schedule, schedule)])
      assert IO.iodata_to_binary(glue) =~ ~s({"f", 0, nif_0, #{flag}})
    end
  end

  describe "compilation" do
    test "fails for functions that Blood doesn't export" do
      assert compile_error("defnif missing(a)") =~
               ~s|sample.native has no function with @export("sample_native_missing")|
    end

    test "rejects an argument count that differs from the export" do
      assert compile_error("defnif count(data)") =~
               "sample_native_count takes 2 arguments, but count has 1"

      assert compile_error("defnif check_even(n, env)") =~
               "takes 1 argument, but check_even has 2"
    end

    test "rejects unsupported Blood types" do
      assert compile_error("defnif takes_term(term)") =~
               "sample_native_takes_term takes bloodlet.Term as argument 1. Bloodlet supports bloodlet.Term only as a return type"
    end

    test "rejects literals in defnif declarations" do
      assert compile_error("defnif count(1, 2)") =~ "expected a function name and variables"
    end

    test "fails for unknown options" do
      assert_raise ArgumentError, ~r/unknown schedule :dirty/, fn ->
        compile("defnif count(data, byte), schedule: :dirty")
      end

      assert_raise ArgumentError, ~r/needs the :otp_app option/, fn ->
        Code.compile_string("defmodule Bloodlet.NoApp, do: use(Bloodlet, package: \"a\")")
      end
    end

    defp compile_error(defnif) do
      Exception.message(assert_raise(CompileError, fn -> compile(defnif) end))
    end

    defp compile(defnif) do
      Code.compile_string("""
      defmodule Bloodlet.Broken#{System.unique_integer([:positive])} do
        use Bloodlet, otp_app: :bloodlet, package: "sample.native"
        #{defnif}
      end
      """)
    end
  end
end
