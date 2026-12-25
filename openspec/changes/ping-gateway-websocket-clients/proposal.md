# Proposal

## Why

The gateway answers the pings of Incus itself and never pings its own WebSocket clients (upmaru/opsmaru-incus#113). Two problems follow:

- Since 7.5 the official client gives its events connection a 30 s read deadline that only a data frame or a server ping extends. Through the gateway a quiet event stream fails after 30 s: `incus monitor` exits, and exec and console operations lose their event listener.
- incusd pings every exec and events connection every 10 s, and each ping restarts the gateway's `idle_timeout`. A client that vanished without closing is therefore not noticed while Incus keeps pinging, and holds its admission slot (two for a shell) until `max_lifetime`, which a host may set to 24 hours.

## What Changes

- The gateway pings every WebSocket client itself, every `ping_interval` (default 8 s, at most 10 s).
- A client that stops answering is closed after `ping_timeout` (default: the larger of 120 s and `idle_timeout`), and its backend connection and admission slot are released. The limit applies once the client has answered a ping, or once Incus has pinged the channel.
- The timer measures bytes from the caller. It stands still while the gateway has paused reading from the caller, and output carries an extra ping at least every 256 KiB between messages, so a slow client that is still reading keeps answering. A larger single message gives it proportionally more time.
- On a channel that Incus does not ping, such as a console, an answer from the client counts as caller activity for `idle_timeout`.

## Capabilities

### Modified Capabilities

- `incus-gateway`: the new requirement "WebSocket caller keepalive" covers gateway pings and the release of clients that stop answering.

## Impact

- `Opsmaru.Incus.Gateway` gains the options `ping_interval` and `ping_timeout`; `Gateway.WebSocket` and `Gateway.WebSocketRelay` implement them. No route, payload, close code from Incus or telemetry key changes; a client closed for silence reports the existing reason `:idle`.
- WebSocket clients of the gateway now receive ping frames, as they do from Incus. Every RFC 6455 client answers them.
- A client that is alive but does not read at all for `ping_timeout`, such as a terminal held with Ctrl-S or `| less`, is closed. Incus closes an event listener like that after 30 s, and keeps an exec connection until its TCP connection stalls.
