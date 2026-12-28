defmodule Examples.Diff do
  @moduledoc "Generates unified diffs."
  use Bloodlet, otp_app: :bloodlet, package: "diff_example"

  @doc "Returns a patch that turns `old` into `new`, or an empty string if they are the same."
  @spec unified(binary(), binary()) :: binary()
  defnif unified(old, new), schedule: :dirty_cpu
end
