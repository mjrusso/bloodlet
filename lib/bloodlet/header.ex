defmodule Bloodlet.Header do
  @moduledoc false

  @types ~w[int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t float double bool]

  def parse(header) do
    for [_, result, name, params] <- Regex.scan(~r/^extern (.+?)(\w+)\(([^()]*)\);/m, header),
        into: %{} do
      {name, {String.trim(result), params}}
    end
  end

  def resolve(exports, declaration, package) do
    prefix = String.replace(package, ".", "_")
    name = String.replace(to_string(declaration.name), ~r/[?!]$/, "")
    symbol = "#{prefix}_#{name}"

    arity = declaration.arity

    with {:ok, {result, params}} <- Map.fetch(exports, symbol),
         {:ok, args, result, ^arity} <- signature(result, params) do
      {:ok, Map.merge(declaration, %{symbol: symbol, args: args, result: result})}
    else
      :error ->
        {:error, "the Blood package #{package} has no function with @export(\"#{symbol}\")"}

      {:ok, _, _, expected} ->
        noun = if expected == 1, do: "argument", else: "arguments"

        {:error,
         "#{symbol} takes #{expected} #{noun}, but #{declaration.name} has #{declaration.arity}"}

      {:error, reason} ->
        {:error, "#{symbol} #{reason}"}
    end
  end

  defp signature(result, params) do
    with {:ok, result} <- result(result),
         {:ok, args, arity} <- arguments(parameters(params), 0, []) do
      if :env in args and result != :term do
        {:error, "accepts bloodlet.Env and must return bloodlet.Term"}
      else
        {:ok, args, result, arity}
      end
    end
  end

  defp parameters("void"), do: []

  defp parameters(params) do
    for param <- String.split(params, ",") do
      String.trim(String.replace(String.trim(param), ~r/\w+$/, ""))
    end
  end

  defp arguments([], n, acc), do: {:ok, Enum.reverse(acc), n}
  defp arguments(["bloodlet_Env *" | rest], n, acc), do: arguments(rest, n, [:env | acc])

  defp arguments(["bloodlet_Resource *" | rest], n, acc),
    do: arguments(rest, n + 1, [{:resource, n} | acc])

  defp arguments(["const " <> item, "size_t" | rest], n, acc) do
    case String.split(item, " *") do
      ["uint8_t", ""] -> arguments(rest, n + 1, [{:binary, n} | acc])
      [type, ""] when type in @types -> arguments(rest, n + 1, [{{:list, type}, n} | acc])
      _ -> unsupported_argument("const " <> item, n)
    end
  end

  defp arguments([type | rest], n, acc) when type in @types,
    do: arguments(rest, n + 1, [{type, n} | acc])

  defp arguments([type | _], n, _), do: unsupported_argument(type, n)

  defp unsupported_argument("bloodlet_Term *", n) do
    {:error,
     "takes bloodlet.Term as argument #{n + 1}. Bloodlet supports bloodlet.Term only as a return type"}
  end

  defp unsupported_argument(type, n),
    do: {:error, "uses unsupported C type #{type} for argument #{n + 1}"}

  defp result("void"), do: {:ok, :void}
  defp result("bloodlet_Term *"), do: {:ok, :term}
  defp result(type) when type in @types, do: {:ok, type}
  defp result(type), do: {:error, "uses unsupported C return type #{type}"}
end
