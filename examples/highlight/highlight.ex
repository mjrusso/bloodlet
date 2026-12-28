defmodule Examples.Highlight do
  @moduledoc "Splits source code into tokens for syntax highlighting."
  use Bloodlet, otp_app: :bloodlet, package: "highlight_example"

  @type tone :: :keyword | :string | :comment | :number | :type | :function | :other

  @doc "Returns a list of tokens for each line. `language` is a file extension, such as `\"ex\"`."
  @spec tokens(String.t(), String.t()) :: [[{tone(), String.t()}]]
  defnif tokens(code, language), schedule: :dirty_cpu
end
