# Proposal

## Why

Macus serves native Incus and the Docker Engine API on one TLS gateway listener built on Cowboy. OTP `:ssl` ends the whole connection when a client sends its TLS 1.3 `close_notify`, so the server cannot answer after the client has finished sending. Macus is therefore moving the listener to `teals` (Hex 0.1.0, upmaru/teals), a rustls TLS 1.3 server that keeps half-close and plugs into Cowboy as a Ranch transport (`Teals.Ranch`). Macus's `add-docker-engine` change (design decision 11, task 1.6) needs an `opsmaru_incus` release whose raw relay works on that transport.

On 2026-12-03 Macus ran its gateway on `Teals.Ranch` in front of isolated Incus 7.0.1. `incus list`, `incus exec` and the events WebSocket worked, but `incus file push` through the native `sftp` raw upgrade forwarded 0 bytes in either direction and ended `idle` after 60 s. The 0.2.10 raw relay matches only `:ssl` and `:tcp` socket messages, so it never sees `{:teals, socket, data}`. It also has two behaviours that would break half-close once the messages are read:

- every TLS `closed` message is treated as the end of both directions, which is true of OTP `:ssl` but not of a half-close transport;
- the first read EOF in either direction starts a fixed drain deadline, so the opposite direction is cut at that deadline even while it is still moving data. An SFTP or Docker exchange in which the server answers a large request after the client's EOF is truncated.

## What Changes

- The raw relay reads the client socket's message tags from the Ranch transport's `messages/0` instead of hard-coding them, and also handles teals's `{:teals_read_closed, socket}`. The backend socket keeps its own `:ssl` or `:gen_tcp` tags.
- A client read EOF (`:tcp_closed` with `exit_on_close: false`, or `:teals_read_closed`) ends only the client-to-backend direction: the relay shuts down writing toward the backend and keeps relaying backend output to the client until the backend ends. Any other `closed` message (`:ssl_closed`, `:teals_closed`) still ends both directions. OTP `:ssl` behaviour is unchanged.
- After one direction ends, the drain bound becomes an inactivity bound: the remaining direction ends when it has moved no data for `min(connection timeout, idle_timeout)`, counted from the first EOF or the last data, whichever is later, rather than at a fixed time after the first EOF. `idle_timeout`, the lease and the absolute `max_lifetime` still apply.
- `teals` becomes a test-only dependency, and the raw relay is verified on a real `Teals.Ranch` listener, including an SFTP-like exchange in which the server writes after the client's `close_notify`, as well as on `ranch_ssl` and `ranch_tcp`.

The HTTP relay and `RawChannel` read only the gateway's own Mint backend sockets (`:ssl` or `:gen_tcp`), never the client socket, and need no change.

## Capabilities

### Modified Capabilities

- `incus-gateway`: "Native raw protocol upgrades" covers Ranch transports other than `ranch_ssl` and `ranch_tcp`, client half-close on transports that keep it, and an activity-based drain.

## Impact

- `Opsmaru.Incus.Gateway.RawRelay` only. No public API changes; hosts on `ranch_ssl` or `ranch_tcp` see the same behaviour except that a half-closed TCP or Unix exchange that keeps moving data is no longer cut at the drain deadline.
- `mix.exs` gains `{:teals, "~> 0.1", only: :test}`. Consumers do not depend on teals; a host that wants half-close brings it and starts its own listener on `Teals.Ranch` with `Teals.Cowboy.StreamHandler`.
- `docs/gateway.md` describes the supported transports and half-close.
