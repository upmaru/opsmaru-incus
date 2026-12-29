defmodule Opsmaru.Incus.GatewayWebSocketKeepaliveTest do
  # Serial: these tests use short limits.
  #
  # A busy machine can hold a process back for longer than any of them, so no
  # test needs something to happen in time. Whether a limit moves is read from
  # the connection, with limits too long to be reached. Where a limit does run
  # out, only the earliest moment is checked, which a slow machine cannot break.
  # The long waits (`@hang`) end a test that would otherwise never end.
  use Opsmaru.TestSupport.GatewayCase, async: false
  require Record
  alias Opsmaru.Incus.Upgrade
  alias Opsmaru.TestSupport.WebSocketFixture

  @operation "/1.0/operations/native/websocket?project=allowed&secret=private"
  @pong 10
  @hang 20_000
  @unreached 60_000

  Record.defrecordp(
    :cowboy,
    :state,
    Record.extract(:state, from_lib: "cowboy/src/cowboy_websocket.erl")
  )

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

  test "a quiet stream is pinged at the interval and kept open by Incus's pings", context do
    for target <- ["/1.0/events", @operation] do
      fixture = backend_ws(context, pings: 50)

      mount_ws(context, fixture,
        ping_interval: 100,
        ping_timeout: @unreached,
        idle_timeout: @unreached
      )

      channel = open(context, target)

      gaps =
        for _ <- 1..15 do
          {frame, waited} = timed(fn -> recv_frame(channel) end)
          assert frame == {:ping, "keepalive"}
          send_frame(channel, {:pong, "keepalive"})
          waited
        end

      # The default interval is 8 s. A held-back machine stretches some gaps, not all.
      assert Enum.min(gaps) < 400

      # Incus still gets its own answer, and never the client's.
      assert_receive {:backend_frame, @pong, "from-incus"}, @hang
      refute_received {:backend_frame, @pong, "keepalive"}

      # The client is silent now, so only Incus's pings can move the idle limit.
      activity = activity(context)
      eventually(fn -> activity(context) > activity end)
      assert Admission.count(context.admission) == 1
      close(channel)
      eventually(fn -> Admission.count(context.admission) == 0 end)
    end
  end

  test "a client that stops answering is released while the backend keeps pinging", context do
    for answers <- [0, 3] do
      fixture = backend_ws(context, pings: 50)
      # Only the client's limit can end the stream.
      mount_ws(context, fixture, ping_interval: 100, ping_timeout: 600, idle_timeout: @unreached)
      opened = now()
      channel = open(context)
      # The socket stays open and unread, as for a client that lost its network.
      last = answer_up_to(channel, answers, opened)
      assert_receive {:stopped, :idle}, @hang
      # Not before the documented time.
      assert now() - last >= 400
      eventually(fn -> Admission.count(context.admission) == 0 end)
      assert_receive {:websocket_peer, _}, @hang
      close(channel)
    end
  end

  test "a large backlog has a ping within every 256 KiB", context do
    chunk = :binary.copy(<<0, 255>>, 8_192)
    count = 256
    fixture = backend_ws(context, [])

    # The interval is too long to add pings of its own.
    mount_ws(context, fixture,
      ping_interval: 10_000,
      ping_timeout: @unreached,
      idle_timeout: @unreached
    )

    channel = open(context)
    assert_receive {:backend_socket, transport, backend}, @hang
    :ok = transport.send(backend, WebSocketFixture.frame(9, "from-incus"))
    eventually(fn -> caller_limit(context) == @unreached end)

    writer =
      Task.async(fn ->
        for _ <- 1..count, do: :ok = transport.send(backend, WebSocketFixture.frame(2, chunk))
      end)

    # However slowly a client reads, it reaches the next ping after 256 KiB, and
    # so has the whole limit for each 256 KiB. 4 MiB in all.
    distances = ping_distances(channel, count * byte_size(chunk))
    assert length(distances) >= 16
    assert Enum.max(distances) <= 262_144
    assert Enum.sum(distances) == count * byte_size(chunk)
    # So the limit itself never has to grow.
    assert caller_limit(context) == @unreached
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
    assert {:binary, <<_::binary-size(1_048_576)>>} = recv_frame(channel)
    assert {:ping, "keepalive-1" = payload} = recv_frame(channel)
    assert caller_limit(context) == 4 * 60_000

    # An answer to an earlier ping does not show that the message was read.
    send_frame(channel, {:pong, "keepalive"})
    send_frame(channel, {:ping, "still here"})
    assert {:pong, "still here"} = recv_frame(channel)
    assert caller_limit(context) == 4 * 60_000

    send_frame(channel, {:pong, payload})
    eventually(fn -> caller_limit(context) == 60_000 end)
    close(channel)
  end

  test "time in which the gateway does not read the client does not count", context do
    fixture = backend_ws(context, pings: 50, gated: true)

    mount_ws(context, fixture,
      ping_interval: 100,
      ping_timeout: @unreached,
      idle_timeout: @unreached
    )

    channel = open(context)
    relay = relay(context)
    eventually(fn -> caller_limit(context) == @unreached end)
    :ok = :inet.setopts(Mint.HTTP.get_socket(:sys.get_state(relay).conn), sndbuf: 1024)
    {_, socket, _} = Process.get(channel.cursor)
    {:ok, _, frame} = Mint.WebSocket.encode(socket, {:binary, :binary.copy(<<7>>, 32_768)})

    writer =
      Task.async(fn ->
        for _ <- 1..128,
            do: {:ok, _} = Mint.WebSocket.stream_request_body(channel.conn, channel.ref, frame)
      end)

    assert_receive {:backend_gated, gate}, @hang
    eventually(fn -> :sys.get_state(relay).input_paused != nil end)
    paused = :sys.get_state(relay).input_paused
    # Not one byte is read from the client now, so it has no limit. Its pings go
    # on: a client may need a frame in time while its own upload is stalled.
    eventually(fn -> caller_limit(context) == :infinity end)
    for _ <- 1..10, do: assert({:ping, "keepalive"} = recv_frame(channel))
    assert :sys.get_state(relay).input_paused == paused
    assert caller_limit(context) == :infinity
    assert Admission.count(context.admission) == 1

    send(gate, :release)
    # The limit applies again once the gateway reads. The fixture needs seconds
    # for the whole upload, and the gateway may pause again meanwhile.
    Task.await(writer, @hang)
    eventually(fn -> caller_limit(context) == @unreached end, 2_000)
    close(channel)
  end

  test "a quiet console stays open while its client answers", context do
    fixture = backend_ws(context, [])
    # A tenth of the client's limit is half a second.
    mount_ws(context, fixture, ping_interval: 100, ping_timeout: 5_000, idle_timeout: @unreached)
    channel = open(context)

    for _ <- 1..3 do
      activity = activity(context)
      assert {:ping, payload} = recv_frame(channel)
      send_frame(channel, {:pong, payload})
      # Incus is silent, so only the answer can move the idle limit.
      eventually(fn -> activity(context) > activity end)
    end

    # The client's own limit has begun to run out, and an answer restores it.
    eventually(fn -> caller_used(context) >= 2 end, 1_000)

    eventually(fn ->
      send_frame(channel, {:pong, "keepalive"})
      caller_used(context) < 2
    end)

    assert Admission.count(context.admission) == 1
    refute_received {:stopped, _}
    close(channel)
  end

  test "a channel Incus does not ping ends at the idle limit, not at the client's", context do
    # The official console client never reads its control channel, so it never
    # answers. A client that answered and then fell silent has a limit of its own.
    for {answers, ping_timeout} <- [{0, 200}, {3, @unreached}] do
      fixture = backend_ws(context, [])

      mount_ws(context, fixture,
        ping_interval: 50,
        ping_timeout: ping_timeout,
        idle_timeout: 900
      )

      opened = now()
      channel = open(context)
      last = answer_up_to(channel, answers, opened)
      assert_receive {:stopped, :idle}, @hang
      assert now() - last >= 900
      close(channel)
    end
  end

  test "answers from the client do not hide a backend that stopped pinging", context do
    ping = WebSocketFixture.frame(9, "from-incus")
    limits = [ping_interval: 50, ping_timeout: @unreached]

    # Incus pings once. From then on the client's answers no longer count.
    mount_ws(context, backend_ws(context, wire: ping), limits ++ [idle_timeout: @unreached])
    channel = open(context)
    assert_receive {:backend_frame, @pong, "from-incus"}, @hang
    eventually(fn -> :sys.get_state(relay(context)).writing == nil end)
    activity = activity(context)
    for _ <- 1..5, do: answer(channel)
    # Its answer shows that the gateway has handled the pongs before it.
    send_frame(channel, {:ping, "still here"})
    assert {:pong, "still here"} = recv_until_pong(channel)
    assert activity(context) == activity
    close(channel)
    eventually(fn -> Admission.count(context.admission) == 0 end)

    # So the idle limit ends the stream under a client that keeps answering.
    assert_receive {:stopped, _}, @hang
    mount_ws(context, backend_ws(context, wire: ping), limits ++ [idle_timeout: 500])
    opened = now()
    channel = open(context)
    assert answer_until_closed(channel) in [{:close, 1008, "Gateway WebSocket deadline"}, :closed]
    assert now() - opened >= 500
    assert_receive {:stopped, :idle}, @hang
    close(channel)
  end

  defp answer(channel) do
    assert {:ping, payload} = recv_frame(channel)
    send_frame(channel, {:pong, payload})
  end

  # Answers up to `count` pings and returns when the last answer was sent. A
  # client that is held back may find the stream ended before.
  defp answer_up_to(_, 0, last), do: last

  defp answer_up_to(channel, count, last) do
    with {:ping, payload} <- recv_frame(channel),
         at = now(),
         :ok <- try_send(channel, {:pong, payload}) do
      answer_up_to(channel, count - 1, at)
    else
      _ -> last
    end
  end

  defp answer_until_closed(channel) do
    case recv_frame(channel) do
      {:ping, payload} ->
        try_send(channel, {:pong, payload})
        answer_until_closed(channel)

      closed ->
        closed
    end
  end

  defp recv_until_pong(channel) do
    case recv_frame(channel) do
      {:ping, _} -> recv_until_pong(channel)
      frame -> frame
    end
  end

  # Bytes of output before each ping, and after the last one.
  defp ping_distances(channel, left, distances \\ [0])
  defp ping_distances(_, 0, distances), do: distances

  defp ping_distances(channel, left, [distance | rest] = distances) do
    case recv_frame(channel) do
      {:binary, bytes} ->
        size = byte_size(bytes)
        ping_distances(channel, left - size, [distance + size | rest])

      {:ping, payload} ->
        send_frame(channel, {:pong, payload})
        ping_distances(channel, left, [0 | distances])
    end
  end

  defp timed(fun) do
    started = now()
    result = fun.()
    {result, now() - started}
  end

  defp now, do: System.monotonic_time(:millisecond)

  defp read_until_closed(port) do
    case :gen_tcp.recv(port, 0, 20_000) do
      {:ok, _} -> read_until_closed(port)
      {:error, reason} -> assert reason == :closed
    end
  end

  # The time Cowboy currently gives the caller to send its next byte.
  defp caller_limit(context), do: cowboy(caller(context), :opts).idle_timeout

  # How many tenths of that time have run out since the last byte.
  defp caller_used(context), do: cowboy(caller(context), :timeout_num)

  defp caller(context) do
    {connection, _, _} = :sys.get_state(:sys.get_state(relay(context)).owner)
    connection
  end

  # When the idle limit last started again.
  defp activity(context), do: :atomics.get(:sys.get_state(relay(context)).clock, 1)

  defp relay(context), do: :sys.get_state(context.admission).slots |> Map.values() |> List.first()

  # A backend that sends no data of its own. `:pings` is its ping interval, as
  # incusd pings events and exec connections; without it, a console. `:wire` is
  # sent with the upgrade. `:gated` stops it reading data frames until released.
  defp backend_ws(context, opts) do
    test = self()

    start_supervised!(
      {WebSocketFixture,
       path: Path.join(context.root, "ws-#{System.unique_integer([:positive])}"),
       wire: Keyword.get(opts, :wire, ""),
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

  defp send_frame(channel, frame), do: :ok = try_send(channel, frame)

  defp try_send(channel, frame) do
    {conn, socket, frames} = Process.get(channel.cursor)
    {:ok, socket, bytes} = Mint.WebSocket.encode(socket, frame)

    {result, conn} =
      case Mint.WebSocket.stream_request_body(conn, channel.ref, bytes) do
        {:ok, conn} -> {:ok, conn}
        {:error, conn, _} -> {:closed, conn}
      end

    Process.put(channel.cursor, {conn, socket, frames})
    result
  end

  defp recv_frame(channel) do
    case Process.get(channel.cursor) do
      {conn, socket, [frame | frames]} ->
        Process.put(channel.cursor, {conn, socket, frames})
        frame

      {conn, socket, []} ->
        case Mint.WebSocket.recv(conn, 0, @hang) do
          {:ok, conn, responses} ->
            bytes = for {:data, _, data} <- responses, into: <<>>, do: data
            {:ok, socket, frames} = Mint.WebSocket.decode(socket, bytes)
            Process.put(channel.cursor, {conn, socket, frames})
            recv_frame(channel)

          {:error, _, :closed, _} ->
            :closed

          {:error, _, reason, _} ->
            flunk("no frame within #{@hang} ms: #{inspect(reason)}")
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
