defmodule Examples.Image do
  @moduledoc "Makes thumbnails."
  use Bloodlet, otp_app: :bloodlet, package: "image_example"

  @doc """
  Returns `{:ok, png}` with a thumbnail at most `width` pixels wide or
  `{:error, reason}` if conversion fails. Accepts PNG, JPEG, GIF and WebP images.
  """
  @spec thumbnail(binary(), pos_integer()) :: {:ok, binary()} | {:error, String.t()}
  defnif thumbnail(data, width), schedule: :dirty_cpu
end
