defmodule Opsmaru.Incus.GatewayWebSocketKeepaliveTest do
  # Serial: every test measures a deadline.
  use Opsmaru.TestSupport.GatewayCase, async: false
  alias Opsmaru.Incus.Upgrade
  alias Opsmaru.TestSupport.WebSocketFixture

  @operation "/1.0/operations/native/websocket?project=allowed&secret=private"
  @pong 10

  setup do
    test = self()
    id = make_ref()

    :telemetry.attach(
      id,
      [:opsmaru_incus, :gateway, :exchange, :stop],
      fn _, _, metadata, _ -> send(test, {:stopped, metadata.reason}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)
  end

  test "a quiet stream meets a client deadline that only frames and pings extend", context do
    for target <- ["/1.0/events", @operation] do
      fixture = backend_ws(context, pings: 50)
      # Backend pings alone would not extend the client's deadline.
      mount_ws(context, fixture, ping_interval: 100, ping_timeout: 1_000, idle_timeout: 500)
      channel = open(context, target)

      for _ <- 1..15 do
        assert {{:ping, "keepalive"}, _} = timed(fn -> recv_frame(channel, 400) end)
        send_frame(channel, {:pong, "keepalive"})
      end

      # Incus still gets its own answer, and never the client's.
      assert_received {:backend_frame, @pong, "from-incus"}
      refute_received {:backend_frame, @pong, "keepalive"}
      assert Admission.count(context.admission) == 1
      close(channel)
      eventually(fn -> Admission.count(context.admission) == 0 end)
    end
  end

  test "a client that stops answering is released while the backend keeps pinging", context do
    for answered <- [0, 3] do
      fixture = backend_ws(context, pings: 50)
      mount_ws(context, fixture, ping_interval: 100, ping_timeout: 600, idle_timeout: 500)
      channel = open(context)

      for _ <- 1..answered//1 do
        assert {:ping, payload} = recv_frame(channel)
        send_frame(channel, {:pong, payload})
      end

      flush_stops()
      # The socket stays open and unread, as for a client that lost its network.
      {_, waited} =
        timed(fn ->
          assert_receive {:stopped, :idle}, 3_000
          eventually(fn -> Admission.count(context.admission) == 0 end)
        end)

      # Not before the documented time, and long before the lifetime.
      assert waited in 400..2_000
      assert_receive {:websocket_peer, _}, 1_000
      close(channel)
    end
  end

  test "a slow client that keeps reading receives a large backlog", context do
    chunk = :binary.copy(<<0, 255>>, 8_192)
    count = 256
    fixture = backend_ws(context, pings: 50, wire: "")

    # The whole output fits the socket buffers, so the gateway writes it at once
    # and then waits. The interval is too long to add pings of its own.
    mount_ws(context, fixture, ping_interval: 400, ping_timeout: 800, idle_timeout: 20_000)
    channel = open(context)
    socket = Mint.HTTP.get_socket(channel.conn)
    :ok = :inet.setopts(socket, recbuf: 8_388_608, buffer: 16_384)
    assert_receive {:backend_socket, transport, backend}, 1_000

    writer =
      Task.async(fn ->
        for _ <- 1..count, do: :ok = transport.send(backend, WebSocketFixture.frame(2, chunk))
      end)

    # About 1.6 MB/s: 256 KiB in a fifth of the limit, everything in three times it.
    {received, elapsed} =
      timed(fn -> read_slowly(channel, count * byte_size(chunk), 10) end)

    assert received == count * byte_size(chunk)
    assert elapsed > 1_800
    assert Admission.count(context.admission) == 1
    refute_received {:stopped, _}
    Task.await(writer)
    close(channel)
  end

  # A client that has read a message and not answered yet looks the same to the
  # gateway as one still reading it. This one never answers, so the only bound
  # is a lower one, which a slow machine cannot break.
  test "one large message gives a client time in proportion to its size", context do
    fixture = backend_ws(context, [])
    mount_ws(context, fixture, ping_interval: 100, ping_timeout: 400, idle_timeout: 20_000)
    channel = open(context)
    port = Mint.HTTP.get_socket(channel.conn)
    assert_receive {:backend_socket, transport, backend}, 1_000

    {_, waited} =
      timed(fn ->
        :ok = transport.send(backend, WebSocketFixture.frame(2, :binary.copy(<<7>>, 1_048_576)))
        # Only a ping from Incus starts the limit, here with the message under way.
        assert {:ok, _} = :gen_tcp.recv(port, 0, 20_000)
        :ok = transport.send(backend, WebSocketFixture.frame(9, "from-incus"))
        read_until_closed(port)
      end)

    assert_receive {:stopped, :idle}, 20_000
    # 1 MiB is four times 256 KiB.
    assert waited >= 4 * 400
    close(channel)
  end

  test "an answer behind a large message brings the ordinary limit back", context do
    fixture = backend_ws(context, [])
    # The limits are read from the connection, not waited for.
    mount_ws(context, fixture, ping_interval: 10_000, ping_timeout: 60_000, idle_timeout: 60_000)
    channel = open(context)
    assert_receive {:backend_socket, transport, backend}, 1_000
    :ok = transport.send(backend, WebSocketFixture.frame(9, "from-incus"))
    eventually(fn -> caller_limit(context) == 60_000 end)

    :ok = transport.send(backend, WebSocketFixture.frame(2, :binary.copy(<<7>>, 1_048_576)))
    assert {:binary, <<_::binary-size(1_048_576)>>} = recv_frame(channel, 20_000)
    assert {:ping, "keepalive-1" = payload} = recv_frame(channel, 20_000)
    assert caller_limit(context) == 4 * 60_000

    # An answer to an earlier ping does not show that the message was read.
    send_frame(channel, {:pong, "keepalive"})
    send_frame(channel, {:ping, "still here"})
    assert {:pong, "still here"} = recv_frame(channel, 20_000)
    assert caller_limit(context) == 4 * 60_000

    send_frame(channel, {:pong, payload})
    eventually(fn -> caller_limit(context) == 60_000 end)
    close(channel)
  end

  test "time in which the gateway does not read the client does not count", context do
    fixture = backend_ws(context, pings: 50, gated: true)
    mount_ws(context, fixture, ping_interval: 100, ping_timeout: 300, idle_timeout: 10_000)
    channel = open(context)
    relay = relay(context)
    :ok = :inet.setopts(Mint.HTTP.get_socket(:sys.get_state(relay).conn), sndbuf: 1024)
    {_, socket, _} = Process.get(channel.cursor)
    {:ok, _, frame} = Mint.WebSocket.encode(socket, {:binary, :binary.copy(<<7>>, 32_768)})

    writer =
      Task.async(fn ->
        for _ <- 1..128,
            do: {:ok, _} = Mint.WebSocket.stream_request_body(channel.conn, channel.ref, frame)
      end)

    assert_receive {:backend_gated, gate}, 2_000
    eventually(fn -> :sys.get_state(relay).input_paused != nil end)
    paused = :sys.get_state(relay).input_paused
    # Three times the limit without one byte read from the client. Its pings go
    # on: a client may need a frame in time while its own upload is stalled.
    pinged_for(channel, 1_000)
    assert :sys.get_state(relay).input_paused == paused
    assert Admission.count(context.admission) == 1

    send(gate, :release)
    Task.await(writer, 10_000)
    eventually(fn -> :sys.get_state(relay).input_paused == nil end)
    # The limit applies again once the gateway reads.
    assert_receive {:stopped, :idle}, 3_000
    close(channel)
  end

  test "a quiet console stays open while its client answers", context do
    fixture = backend_ws(context, [])
    mount_ws(context, fixture, ping_interval: 100, ping_timeout: 800, idle_timeout: 400)
    channel = open(context)

    {_, elapsed} =
      timed(fn ->
        for _ <- 1..15 do
          assert {:ping, payload} = recv_frame(channel)
          send_frame(channel, {:pong, payload})
        end
      end)

    assert elapsed > 1_200
    assert Admission.count(context.admission) == 1
    # Silence from both sides still ends it at the idle limit.
    {_, waited} = timed(fn -> assert_receive {:stopped, :idle}, 3_000 end)
    assert waited in 200..780
    close(channel)
  end

  test "a client that never answers on a channel Incus does not ping keeps the idle limit",
       context do
    # The official console client never reads its control channel.
    fixture = backend_ws(context, [])
    mount_ws(context, fixture, ping_interval: 50, ping_timeout: 200, idle_timeout: 1_200)
    channel = open(context)
    refute_receive {:stopped, _}, 900
    assert Admission.count(context.admission) == 1
    assert_receive {:stopped, :idle}, 2_000
    close(channel)
  end

  test "answers from the client do not hide a backend that stopped pinging", context do
    fixture = backend_ws(context, pings: 50)
    mount_ws(context, fixture, ping_interval: 100, ping_timeout: 5_000, idle_timeout: 500)
    channel = open(context)
    assert_receive {:pinger, pinger}, 1_000
    for _ <- 1..8, do: answer(channel)
    assert Admission.count(context.admission) == 1
    send(pinger, :stop)
    {closed, elapsed} = timed(fn -> answer_until_closed(channel) end)
    assert {:close, 1008, _} = closed
    assert elapsed in 300..2_000
    assert_receive {:stopped, :idle}, 1_000
    close(channel)
  end

  defp answer(channel) do
    assert {:ping, payload} = recv_frame(channel)
    send_frame(channel, {:pong, payload})
  end

  defp pinged_for(channel, left) when left > 0 do
    {frame, waited} = timed(fn -> recv_frame(channel, 400) end)
    assert {:ping, "keepalive"} = frame
    pinged_for(channel, left - waited)
  end

  defp pinged_for(_, _), do: :ok

  defp answer_until_closed(channel) do
    case recv_frame(channel) do
      {:ping, payload} ->
        send_frame(channel, {:pong, payload})
        answer_until_closed(channel)

      closed ->
        closed
    end
  end

  # Reads one socket buffer every `pause` ms, answering pings when reached.
  defp read_slowly(channel, total, pause) do
    {conn, socket, frames} = Process.get(channel.cursor)

    read_slowly(
      channel,
      Mint.HTTP.get_socket(conn),
      {conn, socket},
      frames,
      {0, total},
      pause
    )
  end

  defp read_slowly(channel, port, {conn, socket}, frames, {received, total}, pause) do
    received =
      Enum.reduce(frames, received, fn
        {:binary, bytes}, received ->
          received + byte_size(bytes)

        {:ping, payload}, received ->
          {:ok, _, pong} = Mint.WebSocket.encode(socket, {:pong, payload})
          :ok = :gen_tcp.send(port, pong)
          received

        other, _ ->
          flunk("ended after #{received} bytes: #{inspect(other)}")
      end)

    if received < total do
      Process.sleep(pause)

      case :gen_tcp.recv(port, 0, 5_000) do
        {:ok, bytes} ->
          {:ok, socket, frames} = Mint.WebSocket.decode(socket, bytes)
          read_slowly(channel, port, {conn, socket}, frames, {received, total}, pause)

        {:error, reason} ->
          flunk("ended after #{received} bytes: #{inspect(reason)}")
      end
    else
      received
    end
  end

  defp timed(fun) do
    started = System.monotonic_time(:millisecond)
    result = fun.()
    {result, System.monotonic_time(:millisecond) - started}
  end

  defp flush_stops do
    receive do
      {:stopped, _} -> flush_stops()
    after
      0 -> :ok
    end
  end

  defp read_until_closed(port) do
    case :gen_tcp.recv(port, 0, 20_000) do
      {:ok, _} -> read_until_closed(port)
      {:error, reason} -> assert reason == :closed
    end
  end

  # The time Cowboy currently gives the caller to send its next byte.
  defp caller_limit(context) do
    {connection, _, _} = :sys.get_state(:sys.get_state(relay(context)).owner)
    options = connection |> Tuple.to_list() |> Enum.find(&match?(%{idle_timeout: _}, &1))
    options.idle_timeout
  end

  defp relay(context), do: :sys.get_state(context.admission).slots |> Map.values() |> List.first()

  # A backend that sends no data of its own. `:pings` is its ping interval, as
  # incusd pings events and exec connections; without it, a console. `:gated`
  # stops it reading data frames until released.
  defp backend_ws(context, opts) do
    test = self()

    start_supervised!(
      {WebSocketFixture,
       path: Path.join(context.root, "ws-#{System.unique_integer([:positive])}"),
       wire: "",
       notify: test,
       on_upgrade: fn transport, socket ->
         send(test, {:backend_socket, transport, socket})

         if interval = opts[:pings] do
           send(test, {:pinger, spawn(fn -> ping(transport, socket, interval) end)})
         end
       end,
       frame_handler: fn opcode, data ->
         if (opcode == 2 and opts[:gated]) && !Process.put(:gated, true) do
           send(test, {:backend_gated, self()})

           receive do
             :release -> :ok
           end
         end

         if opcode == @pong, do: send(test, {:backend_frame, opcode, data})
       end},
      id: make_ref()
    )
  end

  defp ping(transport, socket, interval) do
    if transport.send(socket, WebSocketFixture.frame(9, "from-incus")) == :ok do
      receive do
        :stop -> :ok
      after
        interval -> ping(transport, socket, interval)
      end
    end
  end

  defp mount_ws(context, fixture, opts) do
    mount(context, Connection.unix!(WebSocketFixture.path(fixture), owner: :fixture), opts)
  end

  defp open(context, target \\ @operation) do
    {:ok, conn} =
      Mint.HTTP.connect(:http, "localhost", context.port, mode: :passive, protocols: [:http1])

    {:ok, conn, ref} = Mint.WebSocket.upgrade(:ws, conn, target, [auth()])

    {:ok, conn, 101, response, data} =
      Upgrade.receive_response(conn, ref, System.monotonic_time(:millisecond) + 3_000, 1_048_576)

    {:ok, conn, socket} = Mint.WebSocket.new(conn, ref, 101, response, mode: :passive)
    {:ok, socket, frames} = Mint.WebSocket.decode(socket, IO.iodata_to_binary(Enum.reverse(data)))
    cursor = make_ref()
    Process.put(cursor, {conn, socket, frames})
    %{conn: conn, ref: ref, cursor: cursor}
  end

  defp send_frame(channel, frame) do
    {conn, socket, frames} = Process.get(channel.cursor)
    {:ok, socket, bytes} = Mint.WebSocket.encode(socket, frame)
    {:ok, conn} = Mint.WebSocket.stream_request_body(conn, channel.ref, bytes)
    Process.put(channel.cursor, {conn, socket, frames})
  end

  defp recv_frame(channel, timeout \\ 3_000) do
    case Process.get(channel.cursor) do
      {conn, socket, [frame | frames]} ->
        Process.put(channel.cursor, {conn, socket, frames})
        frame

      {conn, socket, []} ->
        case Mint.WebSocket.recv(conn, 0, timeout) do
          {:ok, conn, responses} ->
            bytes = for {:data, _, data} <- responses, into: <<>>, do: data
            {:ok, socket, frames} = Mint.WebSocket.decode(socket, bytes)
            Process.put(channel.cursor, {conn, socket, frames})
            recv_frame(channel, timeout)

          {:error, _, :closed, _} ->
            :closed

          {:error, _, reason, _} ->
            flunk("no frame within #{timeout} ms: #{inspect(reason)}")
        end
    end
  end

  defp close(channel), do: Mint.HTTP.close(channel.conn)

  defp eventually(fun, attempts \\ 200)
  defp eventually(fun, 0), do: assert(fun.())

  defp eventually(fun, attempts) do
    unless fun.() do
      Process.sleep(10)
      eventually(fun, attempts - 1)
    end
  end
end
