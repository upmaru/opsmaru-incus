defmodule Opsmaru.Incus.WebSocketFailureTest do
  # Its write-budget tests set VM-wide trace patterns on WebSocket.now/0 and setopts under TraceLock.
  use ExUnit.Case, async: true
  import Opsmaru.TestSupport.Monitor, only: [monitor!: 1]
  alias Opsmaru.Incus

  alias Opsmaru.Incus.{
    Connection,
    Context,
    Error,
    EventListener,
    Migration,
    Operation,
    Response,
    Server,
    WebSocket
  }

  alias Opsmaru.TestSupport.{HTTPFixture, TLSIdentity, TraceLock, WebSocketFixture}

  setup do
    root = Path.join(System.tmp_dir!(), "op-wsf-#{System.unique_integer([:positive])}")
    File.mkdir!(root)
    File.chmod!(root, 0o700)
    on_exit(fn -> File.rm_rf!(root) end)
    %{root: root}
  end

  for transport <- [:gen_tcp, :ssl] do
    test "#{transport} opted-in receive pauses with a bounded queue and resumes in order",
         %{root: root} do
      {client, fixture, tag} =
        peer(root, unquote(transport),
          websocket_backpressure: true,
          max_chunk_bytes: 16_384,
          queue_limit: 4
        )

      assert {:ok, channel} = WebSocket.open(client, "/1.0/events")
      assert_receive {:peer, ^tag, process}, 1_000

      payloads = for index <- 1..128, do: <<index::32, 0::size(16_380 * 8)>>
      frames = Enum.map(payloads, &WebSocketFixture.frame(2, &1))
      send(process, {:stream, [frames, WebSocketFixture.frame(8, <<1000::16>>)]})

      await_buffered(channel, System.monotonic_time(:millisecond) + 2_000)
      ref = channel.ref
      refute_receive {^ref, :error, _}, 100
      assert :sys.get_state(channel.pid).queued in 1..4

      assert {:ok, other} = WebSocket.open(client, "/1.0/events")
      assert_receive {:peer, ^tag, _}, 1_000
      assert :ok = WebSocket.close(other)

      for payload <- payloads do
        result = WebSocket.recv(channel, 2_000)

        assert match?({:ok, {:binary, ^payload}}, result),
               inspect({result, Process.info(self(), :messages)})
      end

      assert :eof = WebSocket.recv(channel, 2_000)
      assert :ok = WebSocket.close(channel)
      assert length(HTTPFixture.requests(fixture)) == 2
    end

    test "#{transport} blocked writes retain deadline budgets despite delayed observation", %{
      root: root
    } do
      # Before anything starts a clock: none may run while waiting for the lock.
      TraceLock.acquire!()

      {client, fixture, _tag} =
        peer(
          root,
          unquote(transport),
          [
            timeout: 30_000,
            stream_timeout: 3_000,
            max_response_bytes: 1_048_576,
            max_stream_bytes: 67_108_864
          ],
          30_000
        )

      assert {:ok, channel} = WebSocket.open(client, "/1.0/events")
      state = :sys.get_state(channel.pid)
      socket = Mint.HTTP.get_socket(state.conn)
      assert :ok = small_socket_buffer(unquote(transport), socket)

      monitor = Process.monitor(channel.pid)
      trace_write_budgets(channel.pid)
      bytes = :binary.copy(<<7>>, 1_048_576)

      result =
        Enum.reduce_while(1..64, :still_buffering, fn _, _ ->
          case WebSocket.send_frame(channel, {:binary, bytes}) do
            :ok -> {:cont, :still_buffering}
            error -> {:halt, error}
          end
        end)

      assert {:error, %Error{kind: kind}} = result
      assert kind in [:deadline, :channel_closed]

      if kind == :channel_closed do
        ref = channel.ref
        assert_receive {^ref, :error, %Error{kind: :deadline}}, 5_000
      end

      Process.sleep(750)
      assert_receive {:DOWN, ^monitor, :process, _, :normal}, 5_000
      barrier = :erlang.trace_delivered(:all)
      assert_receive {:trace_delivered, :all, ^barrier}, 5_000
      budgets = write_budgets(channel.pid, state.deadline, client.connection.timeout)
      assert budgets != []

      for {actual, expected, close?} <- budgets do
        assert actual == expected
        assert actual in 1..client.connection.stream_timeout
        assert close?
      end

      assert [%{method: "GET"}] = HTTPFixture.requests(fixture)
    end

    test "#{transport} transport loss fails a pending reader without a clean EOF notice", %{
      root: root
    } do
      {client, fixture, tag} = peer(root, unquote(transport))
      assert {:ok, channel} = WebSocket.open(client, "/1.0/events")
      assert_receive {:peer, ^tag, process}, 1_000
      reader = Task.async(fn -> WebSocket.recv(channel, 1_000) end)
      await_reader(channel, System.monotonic_time(:millisecond) + 1_000)
      monitor = monitor!(channel.pid)
      send(process, :drop)
      assert {:error, %Error{kind: :channel_io}} = Task.await(reader)
      ref = channel.ref
      assert_receive {^ref, :error, %Error{kind: :channel_io}}, 1_000
      refute_received {^ref, :eof}
      assert_receive {:DOWN, ^monitor, :process, _, :normal}, 1_000
      assert [%{method: "GET"}] = HTTPFixture.requests(fixture)
    end
  end

  test "transport loss makes listener wait fail rather than recording successful completion", %{
    root: root
  } do
    {client, fixture, tag} = peer(root, :gen_tcp)
    assert {:ok, listener} = EventListener.open(client)
    assert_receive {:peer, ^tag, process}, 1_000
    send(process, :drop)
    assert {:error, %Error{kind: :channel_io}} = EventListener.wait(listener, 1_000)
    assert {:error, %Error{kind: :channel_io}} = EventListener.wait(listener, 1_000)
    refute EventListener.active?(listener)
    assert [%{method: "GET"}] = HTTPFixture.requests(fixture)
  end

  test "transport loss fails migration relay and retains both accepted operations without cancelling",
       %{root: root} do
    {source, source_fixture, source_tag} = peer(root, :gen_tcp)
    {target, target_fixture, target_tag} = peer(root, :gen_tcp)

    migration = %Migration{
      mode: :relay,
      source: operation(source, "source"),
      target: operation(target, "target")
    }

    relay = Task.async(fn -> Migration.relay(migration, timeout: 1_000) end)
    assert_receive {:peer, ^source_tag, source_peer}, 1_000
    assert_receive {:peer, ^target_tag, _}, 1_000
    send(source_peer, :drop)

    assert {:error, %Error{response: %{accepted: ^migration, error: %Error{kind: kind}}}} =
             Task.await(relay)

    # A pump scheduled after actor termination observes the closed local handle.
    assert kind in [:channel_io, :channel_closed]

    for fixture <- [source_fixture, target_fixture] do
      assert [%{method: "GET"}] = HTTPFixture.requests(fixture)
    end
  end

  defp operation(client, id) do
    response = %Response{
      type: "async",
      operation: "/1.0/operations/" <> id,
      connection: client.connection,
      identity: client.context.identity,
      metadata: %{"id" => id, "metadata" => %{"control" => "private-control"}}
    }

    {:ok, operation} = Operation.from_response(client, response)
    operation
  end

  defp await_reader(channel, deadline) do
    if is_nil(:sys.get_state(channel.pid).pending) do
      assert System.monotonic_time(:millisecond) < deadline
      Process.sleep(1)
      await_reader(channel, deadline)
    end
  end

  defp await_buffered(channel, deadline) do
    if :sys.get_state(channel.pid).queued == 0 do
      assert System.monotonic_time(:millisecond) < deadline
      Process.sleep(1)
      await_buffered(channel, deadline)
    end
  end

  defp small_socket_buffer(:ssl, socket), do: :ssl.setopts(socket, sndbuf: 1024)
  defp small_socket_buffer(:gen_tcp, socket), do: :inet.setopts(socket, sndbuf: 1024)

  defp trace_write_budgets(pid) do
    patterns = [{WebSocket, :now, 0}, {:inet, :setopts, 2}, {:ssl, :setopts, 2}]

    on_exit(fn ->
      for pattern <- patterns, do: :erlang.trace_pattern(pattern, false, [:local])
    end)

    :erlang.trace_pattern({WebSocket, :now, 0}, [{:_, [], [{:return_trace}]}], [:local])

    for transport <- [:inet, :ssl],
        do: :erlang.trace_pattern({transport, :setopts, 2}, true, [:local])

    :erlang.trace(pid, true, [:call])
  end

  defp write_budgets(pid, deadline, maximum, clock \\ nil) do
    receive do
      {:trace, ^pid, :return_from, {WebSocket, :now, 0}, tick} ->
        write_budgets(pid, deadline, maximum, tick)

      {:trace, ^pid, :call, {transport, :setopts, [_, options]}}
      when transport in [:inet, :ssl] ->
        case Keyword.fetch(options, :send_timeout) do
          {:ok, timeout} ->
            assert is_integer(clock), "missing channel clock trace"

            [
              {timeout, min(maximum, deadline - clock), options[:send_timeout_close]}
              | write_budgets(pid, deadline, maximum, clock)
            ]

          :error ->
            write_budgets(pid, deadline, maximum, clock)
        end
    after
      0 -> []
    end
  end

  defp peer(root, transport, budgets \\ [], peer_timeout \\ 2_000) do
    identity =
      if transport == :ssl,
        do: TLSIdentity.generate(root, "tls-#{System.unique_integer([:positive])}", "localhost")

    owner = self()
    ref = make_ref()

    options =
      if identity,
        do: [certfile: identity.certfile, keyfile: identity.keyfile],
        else: [path: Path.join(root, "s-#{System.unique_integer([:positive])}")]

    fixture =
      start_supervised!(
        {HTTPFixture,
         [
           transport: transport,
           handler: fn request ->
             %{
               upgrade: fn adapter, socket ->
                 accept =
                   Base.encode64(
                     :crypto.hash(
                       :sha,
                       request.headers["sec-websocket-key"] <>
                         "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
                     )
                   )

                 :ok =
                   adapter.send(
                     socket,
                     "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Accept: #{accept}\r\n\r\n"
                   )

                 send(owner, {:peer, ref, self()})

                 peer_commands(adapter, socket, peer_timeout)
               end
             }
           end
         ] ++ options},
        id: ref
      )

    endpoint = HTTPFixture.endpoint(fixture)

    connection =
      if identity,
        do:
          Connection.https!(
            endpoint.url,
            [
              owner: :fixture,
              tls: [
                cacertfile: identity.cafile,
                certfile: identity.certfile,
                keyfile: identity.keyfile
              ]
            ] ++ budgets
          ),
        else: Connection.unix!(endpoint.socket, [owner: :fixture] ++ budgets)

    client = %Incus{
      connection: connection,
      context: Context.new!(owner: :fixture, identity: :verified, ready?: fn -> true end),
      server: %Server{}
    }

    {client, fixture, ref}
  end

  defp peer_commands(adapter, socket, peer_timeout) do
    receive do
      {:stream, frames} ->
        :ok = adapter.send(socket, frames)
        peer_commands(adapter, socket, peer_timeout)

      :drop ->
        :ok
    after
      peer_timeout -> :ok
    end
  end
end
