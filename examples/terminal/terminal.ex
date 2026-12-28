defmodule Examples.Terminal do
  @moduledoc """
  A process that runs a command in a terminal emulator.

  When the command ends, the caller of `start_link/2` receives
  `{:terminal, pid, status}`. The status is `{:exited, code}`,
  `{:signaled, number}` or `:unknown`. The screen remains available after exit.
  Call `GenServer.stop(pid)` when you no longer need the screen.
  """
  use GenServer

  defmodule Native do
    @moduledoc false
    use Bloodlet, otp_app: :bloodlet, package: "terminal_example"

    defnif start(command, rows, cols), schedule: :dirty_io
    defnif read(terminal), schedule: :dirty_cpu
    defnif write(terminal, data), schedule: :dirty_io
    defnif resize(terminal, cols, rows), schedule: :dirty_cpu
    defnif screen(terminal, html), schedule: :dirty_cpu
    defnif finish(terminal), schedule: :dirty_io
  end

  @doc "Runs a shell command in a terminal with `:rows` (default 24) and `:cols` (default 80)."
  def start_link(command, opts \\ []) do
    GenServer.start_link(__MODULE__, {self(), command, opts})
  end

  @doc """
  Queues input for the command. Use `"\\r"` for Enter.
  A return value of `:ok` doesn't guarantee that the child received the input.
  """
  def write(terminal, data), do: GenServer.call(terminal, {:write, data})

  @doc """
  Resizes the screen and, while the command is running, its pseudoterminal (PTY).
  Returns `:ok` on success. If the PTY resize fails, returns `{:error, reason}`
  and keeps the new screen dimensions.
  """
  def resize(terminal, cols, rows), do: GenServer.call(terminal, {:resize, cols, rows})

  @doc "Returns the screen as `:text` or `:html`."
  def screen(terminal, format \\ :text), do: GenServer.call(terminal, {:screen, format})

  @impl true
  def init({owner, command, opts}) do
    # The BEAM ignores this signal by default, so the system discards the exit status of commands
    # that a NIF starts. This setting is for the whole BEAM. An application would set it once, when
    # it starts. Ports and System.cmd/3 still work.
    :os.set_signal(:sigchld, :default)

    case Native.start(command, opts[:rows] || 24, opts[:cols] || 80) do
      {:ok, native} -> {:ok, %{native: native, owner: owner}, {:continue, :read}}
      {:error, message} -> {:stop, message}
    end
  end

  @impl true
  def handle_continue(:read, state) do
    if Native.read(state.native) == :closed do
      send(state.owner, {:terminal, self(), Native.finish(state.native)})
    end

    {:noreply, state}
  end

  @impl true
  def handle_info({:select, _native, _ref, :ready_input}, state) do
    {:noreply, state, {:continue, :read}}
  end

  def handle_info({:select, native, _ref, :ready_output}, state) do
    Native.write(native, "")
    {:noreply, state}
  end

  @impl true
  def handle_call({:write, data}, _from, state) do
    {:reply, Native.write(state.native, data), state}
  end

  def handle_call({:resize, cols, rows}, _from, state) do
    {:reply, Native.resize(state.native, cols, rows), state}
  end

  def handle_call({:screen, format}, _from, state) do
    {:reply, Native.screen(state.native, format == :html), state}
  end
end
