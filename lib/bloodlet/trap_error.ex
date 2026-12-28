defmodule Bloodlet.TrapError do
  @moduledoc """
  Raised when the Blood runtime reports a trap, such as division by zero.

  The message identifies the trap and its source file and line number.
  A trap can leak memory allocated during the call.
  """
  defexception [:message]

  @type t :: %__MODULE__{message: String.t()}
end
