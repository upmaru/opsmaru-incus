if Code.ensure_loaded?(Plug.Conn) and Code.ensure_loaded?(:cowboy_websocket) do
  defmodule Opsmaru.Incus.Gateway.WebSocket do
    @moduledoc """
    Native WebSocket adapter for a host-owned Plug.Cowboy listener.

    Data and native JSON control messages are relayed unchanged. RFC 6455
    ping/pong negotiation is local to each independently negotiated connection;
    backend close codes/reasons are preserved. No Phoenix framing is added.

    The gateway pings the caller itself, every `:ping_interval` and after every
    256 KiB of output. A caller that has answered, or whose channel Incus
    pings, is closed when no byte arrives from it for `:ping_timeout`.
    """
    alias Opsmaru.Incus.Gateway.{Exchange, Failure, Headers, HTTPRelay, WebSocketRelay}

    # The payload incusd uses.
    @ping {:ping, "keepalive"}
    # A caller answers a ping only after reading the output queued before it.
    # Pings at this distance let a slow caller answer while it works through a
    # backlog.
    @ping_bytes 262_144

    def upgrade(conn, gateway, request, admitted) do
      exchange = HTTPRelay.exchange(conn)

      with {:ok, owner} <- frontend(conn),
           :ok <- handshake(conn, request),
           {:ok, headers, :none} <-
             Headers.request(conn.req_headers, gateway.max_header_bytes, 0),
           {:ok, relay, response_headers} <-
             WebSocketRelay.open(
               gateway,
               request,
               admitted,
               owner,
               strip_negotiation(headers),
               exchange
             ) do
        conn = %{conn | resp_headers: response_headers ++ conn.resp_headers}

        try do
          :ok = WebSocketRelay.commit(relay)

          conn
          |> Plug.Conn.upgrade_adapter(
            :websocket,
            {__MODULE__,
             %{
               relay: relay,
               exchange: exchange,
               ping_interval: gateway.ping_interval,
               ping_timeout: gateway.ping_timeout
             },
             %{
               compress: false,
               active_n: 1,
               # The relay watchdog guards both directions. Cowboy's receive-only
               # timer guards the caller once `expect_answers/1` starts it.
               idle_timeout: :infinity,
               max_frame_size:
                 min(gateway.max_request_bytes, gateway.connection.max_response_bytes),
               validate_utf8: true
             }}
          )
          |> handover(relay, exchange)
        rescue
          _ ->
            WebSocketRelay.close(relay)

            HTTPRelay.fail(
              conn,
              Failure.new(501, "WebSocket adapter is unavailable", :sent, reason: :unsupported)
            )
        end
      else
        {:http, status, headers, body} ->
          conn = %{conn | resp_headers: headers ++ conn.resp_headers}

          Plug.Conn.send_resp(conn, status, body)

        {:error, %Failure{} = failure} ->
          HTTPRelay.fail(conn, failure)

        _ ->
          HTTPRelay.fail(
            conn,
            Failure.new(400, "Invalid WebSocket upgrade", :not_sent, reason: :invalid_request)
          )
      end
    end

    # The upgrade is committed: the relay owns the exchange from here and
    # reports its end. The Plug request process no longer finishes it.
    defp handover(conn, relay, exchange) do
      if Exchange.active?(exchange) do
        Exchange.status(exchange, 101)
        WebSocketRelay.adopt(relay)
        Exchange.transfer(exchange, relay)
        HTTPRelay.put_exchange(conn, Exchange.inert())
      else
        conn
      end
    end

    defp frontend(%Plug.Conn{adapter: {Plug.Cowboy.Conn, %{pid: pid, version: :"HTTP/1.1"}}}),
      do: {:ok, pid}

    defp frontend(_),
      do:
        {:error,
         Failure.new(501, "WebSockets require a native HTTP/1.1 adapter", :not_sent,
           reason: :unsupported
         )}

    defp handshake(conn, %{method: "GET", path: path}) do
      key = Plug.Conn.get_req_header(conn, "sec-websocket-key")

      valid_key =
        case key do
          [value] -> match?({:ok, <<_::128>>}, Base.decode64(value))
          _ -> false
        end

      connection =
        for value <- Plug.Conn.get_req_header(conn, "connection"),
            token <- String.split(value, ","),
            do: token |> String.trim() |> String.downcase()

      if native_route?(path) and valid_key and "upgrade" in connection and
           Plug.Conn.get_req_header(conn, "sec-websocket-version") == ["13"] and
           Plug.Conn.get_req_header(conn, "sec-websocket-protocol") == [] and
           Plug.Conn.get_req_header(conn, "transfer-encoding") == [] and
           not :cowboy_req.has_body(elem(conn.adapter, 1)),
         do: :ok,
         else:
           {:error,
            Failure.new(400, "Invalid WebSocket upgrade", :not_sent, reason: :invalid_request)}
    end

    defp handshake(_, _),
      do:
        {:error,
         Failure.new(400, "Invalid WebSocket upgrade", :not_sent, reason: :invalid_request)}

    defp native_route?("/1.0/events"), do: true
    defp native_route?(path), do: Regex.match?(~r{\A/1\.0/operations/[^/]+/websocket\z}, path)

    defp strip_negotiation(headers),
      do: Enum.reject(headers, fn {name, _} -> String.starts_with?(name, "sec-websocket-") end)

    def websocket_init(state) do
      case WebSocketRelay.attach(state.relay) do
        {:ok, clock, pinged} ->
          schedule_ping(state)

          state =
            Map.merge(state, %{
              monitor: Process.monitor(state.relay),
              input_paused: nil,
              clock: clock,
              pinged: pinged,
              answers: false,
              unpinged: 0
            })

          if pinged, do: expect_answers(state), else: {[], state}

        _ ->
          {[{:close, 1011, "Gateway channel ended"}], state}
      end
    end

    def websocket_handle({kind, payload}, state) when kind in [:text, :binary] do
      case WebSocketRelay.send_frame(state.relay, {kind, payload}) do
        :ok -> {[], state}
        {:pause, ref} -> {pause(state), %{state | input_paused: ref}}
        _ -> {[{:close, 1011, "Gateway channel ended"}], state}
      end
    end

    # Hop-local RFC controls, distinct from native Incus JSON resize/signal/exit
    # control messages. Cowboy answers a ping itself. Where Incus pings the
    # channel it must keep doing so: a caller's answer does not hide a silent
    # backend from the idle timeout.
    def websocket_handle(control, state) do
      unless state.pinged, do: WebSocketRelay.caller_alive(state.clock)
      if pong?(control), do: expect_answers(state), else: {[], state}
    end

    def websocket_info({:gateway_ws_frames, relay, frames}, %{relay: relay} = state) do
      send(self(), {:gateway_ws_ack, relay})
      Enum.flat_map_reduce(frames, state, &mark/2)
    end

    def websocket_info({:gateway_ws_ping, relay}, %{relay: relay} = state) do
      schedule_ping(state)
      {[@ping], %{state | unpinged: 0}}
    end

    def websocket_info({:gateway_ws_pinged, relay}, %{relay: relay} = state),
      do: expect_answers(%{state | pinged: true})

    def websocket_info({:gateway_ws_ack, relay}, %{relay: relay} = state) do
      WebSocketRelay.ack(relay)
      {[], state}
    end

    def websocket_info(
          {:gateway_ws_resume, relay, ref},
          %{relay: relay, input_paused: ref} = state
        ),
        do: {resume(state), %{state | input_paused: nil}}

    def websocket_info({:gateway_ws_close, relay, code, reason}, %{relay: relay} = state),
      do: {[{:close, code, reason}], state}

    def websocket_info({:DOWN, ref, :process, relay, _}, %{relay: relay, monitor: ref} = state),
      do: {[{:close, 1011, "Gateway channel ended"}], state}

    def websocket_info(_, state), do: {[], state}

    defp schedule_ping(state),
      do: Process.send_after(self(), {:gateway_ws_ping, state.relay}, state.ping_interval)

    # Cowboy's timer restarts on every byte received, so part of a large frame
    # counts. It has ten steps, and a blocked write to the caller delays it
    # instead of using it up.
    defp expect_answers(%{answers: true} = state), do: {[], state}

    defp expect_answers(state) do
      commands = if state.input_paused, do: [], else: [answer_within(state.ping_timeout)]
      {commands, %{state | answers: true}}
    end

    # Answers cannot be read while input is paused, so the timer stops too.
    defp pause(%{answers: true}), do: [{:active, false}, answer_within(:infinity)]
    defp pause(_), do: [{:active, false}]

    defp resume(%{answers: true} = state),
      do: [{:active, true}, answer_within(state.ping_timeout)]

    defp resume(_), do: [{:active, true}]

    defp answer_within(timeout), do: {:set_options, %{idle_timeout: timeout}}

    defp mark({kind, payload} = frame, state) when kind in [:text, :binary] do
      unpinged = state.unpinged + byte_size(payload)

      if unpinged >= @ping_bytes and state.input_paused == nil,
        do: {[frame, @ping], %{state | unpinged: 0}},
        else: {[frame], %{state | unpinged: unpinged}}
    end

    defp mark(frame, state), do: {[frame], state}

    defp pong?(:pong), do: true
    defp pong?({:pong, _}), do: true
    defp pong?(_), do: false

    def terminate({:remote, code, reason}, _, state),
      do: WebSocketRelay.close(state.relay, {:close, code, reason})

    def terminate(reason, _, state) do
      exchange = Map.get(state, :exchange) || Exchange.inert()

      case reason do
        :timeout -> Exchange.interrupt(exchange, :idle)
        {:error, _} -> Exchange.interrupt(exchange, :caller_closed)
        _ -> :ok
      end

      WebSocketRelay.close(state.relay)
    end
  end
end
