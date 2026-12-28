defmodule Bloodlet.NotifyTest do
  use ExUnit.Case, async: true

  alias Bloodlet.TestNative

  setup do
    {:ok, socket} = :socket.open(:inet, :dgram)
    :ok = :socket.bind(socket, %{family: :inet, addr: {127, 0, 0, 1}, port: 0})
    on_exit(fn -> :socket.close(socket) end)
    {:ok, fd} = :socket.getopt(socket, {:otp, :fd})
    %{socket: socket, fd: fd, resource: TestNative.new_number(1)}
  end

  defp make_readable(socket) do
    {:ok, address} = :socket.sockname(socket)
    :ok = :socket.sendto(socket, "data", address)
  end

  test "a process gets a message when it can read", %{socket: socket, fd: fd, resource: resource} do
    TestNative.watch(resource, fd)
    refute_receive {:select, _, _, _}, 50
    make_readable(socket)
    assert_receive {:select, ^resource, :undefined, :ready_input}
    TestNative.unwatch(resource)
  end

  test "another process can take over", %{socket: socket, fd: fd, resource: resource} do
    parent = self()

    {first, monitor} =
      spawn_monitor(fn ->
        TestNative.watch(resource, fd)
        TestNative.unwatch(resource)
        send(parent, :unwatched)
        receive do: (:exit -> :ok)
      end)

    assert_receive :unwatched
    TestNative.watch(resource, fd)

    send(first, :exit)
    assert_receive {:DOWN, ^monitor, _, _, _}
    refute_receive {:select, _, _, _}, 50

    make_readable(socket)
    assert_receive {:select, ^resource, :undefined, :ready_input}
    TestNative.unwatch(resource)
  end

  test "another process can watch after the first one ends", context do
    %{socket: socket, fd: fd, resource: resource} = context
    {_first, monitor} = spawn_monitor(fn -> TestNative.watch(resource, fd) end)
    assert_receive {:DOWN, ^monitor, _, _, _}

    TestNative.watch(resource, fd)
    make_readable(socket)
    assert_receive {:select, ^resource, :undefined, :ready_input}
    TestNative.unwatch(resource)
  end

  test "a failed registration can be retried", %{socket: socket, fd: fd, resource: resource} do
    assert_raise ArgumentError, fn -> TestNative.watch(resource, -1) end
    TestNative.watch(resource, fd)
    make_readable(socket)
    assert_receive {:select, ^resource, :undefined, :ready_input}
    TestNative.unwatch(resource)
  end
end
