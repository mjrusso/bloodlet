defmodule Bloodlet.Error do
  @moduledoc """
  Raised when a NIF calls `env.raise(message)`.

  If resource allocation fails, `env.resource(value)` raises this exception.
  `env.resource_with(value, drop)` returns `.Err(value)` so the caller can
  release the value.

  Bloodlet also raises this exception when a call nests `with` on the same
  resource or when an earlier trap left the resource unusable.
  """
  defexception [:message]

  @type t :: %__MODULE__{message: String.t()}
end
