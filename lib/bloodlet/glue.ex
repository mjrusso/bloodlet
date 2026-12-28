defmodule Bloodlet.Glue do
  @moduledoc false

  @runtime_path Path.expand("../../c_src/bloodlet.c", __DIR__)
  @external_resource @runtime_path
  for header <- Path.wildcard(Path.join(Path.dirname(@runtime_path), "*.h")) do
    @external_resource header
  end

  @runtime Regex.replace(~r/^#include "(.+?\.h)"$/m, File.read!(@runtime_path), fn _, header ->
             File.read!(Path.join(Path.dirname(@runtime_path), header))
           end)

  @flags %{
    normal: "0",
    dirty_cpu: "ERL_NIF_DIRTY_JOB_CPU_BOUND",
    dirty_io: "ERL_NIF_DIRTY_JOB_IO_BOUND"
  }

  def generate(module, prefix, nifs) do
    nifs = Enum.with_index(nifs)

    table =
      for {nif, index} <- nifs do
        ~s(    {"#{nif.name}", #{nif.arity}, nif_#{index}, #{@flags[nif.schedule]}},\n)
      end

    [
      @runtime,
      ~s(\n#include "#{prefix}.h"\n),
      for({nif, index} <- nifs, do: function(nif, index, prefix)),
      ["\nstatic ErlNifFunc functions[] = {\n", table, "};\n\n"],
      "ERL_NIF_INIT(#{module}, functions, load, NULL, upgrade, NULL)\n"
    ]
  end

  defp function(nif, index, prefix) do
    {declarations, passed} =
      nif.args
      |> Enum.map(fn
        :env -> {"", "&call"}
        {type, n} -> argument(type, n)
      end)
      |> Enum.unzip()

    result = if nif.result == :void, do: "", else: "#{c_type(nif.result)} result = "

    """

    static ERL_NIF_TERM nif_#{index}(ErlNifEnv *env, int argc, const ERL_NIF_TERM argv[]) {
        (void)argc, (void)argv;
        struct bloodlet_Resource *resources[#{max(nif.arity, 1)}];
        struct bloodlet_Env call = {.env = env, .resources = resources};
    #{declarations}\
        if (!begin(&call))
            return enif_schedule_nif(env, "nif_#{index}", ERL_NIF_DIRTY_JOB_CPU_BOUND, nif_#{index}, argc, argv);
        #{result}#{nif.symbol}(#{Enum.join(passed, ", ")});
        end(&call);
        if (#{prefix}_last_trap_code() != 0) return trapped(&call, #{prefix}_last_trap_msg());
        return #{make(nif.result)};
    }
    """
  end

  # Returns the C code that declares and reads an argument, and the code that passes it to Blood.
  defp argument(:binary, n) do
    {declare("ErlNifBinary a#{n};", "enif_inspect_binary(env, argv[#{n}], &a#{n})"),
     "a#{n}.data, a#{n}.size"}
  end

  defp argument({:list, type}, n) do
    {declare(
       "const #{type} *a#{n}; size_t n#{n};",
       "get_#{type}_list(env, argv[#{n}], &a#{n}, &n#{n})"
     ), "a#{n}, n#{n}"}
  end

  defp argument(:resource, n) do
    {declare("struct bloodlet_Resource *a#{n};", "get_resource(&call, argv[#{n}], &a#{n})"),
     "a#{n}"}
  end

  defp argument(type, n) do
    {declare("#{type} a#{n};", "get_#{type}(env, argv[#{n}], &a#{n})"), "a#{n}"}
  end

  defp declare(variables, get) do
    """
        #{variables}
        if (!#{get}) return enif_make_badarg(env);
    """
  end

  defp make(:void), do: ~s[enif_make_atom(env, "ok")]
  defp make(:term), do: "make_term(&call, result)"
  defp make(type), do: "make_#{type}(env, result)"

  defp c_type(:term), do: "bloodlet_Term *"
  defp c_type(type), do: type
end
