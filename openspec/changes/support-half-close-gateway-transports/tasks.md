# Tasks

## 1. Raw relay transports

- [x] 1.1 Read the client socket's data, closed, error and passive tags from `transport.messages/0`, and handle `{:teals_read_closed, socket}`; keep the backend's `:ssl` or `:gen_tcp` tags.
- [x] 1.2 End only the client-to-backend direction on a client read EOF that leaves the socket writable, and both directions on a message that ends the connection; ignore a repeated close for a direction that has already ended.
- [x] 1.3 Replace the fixed drain deadline with an inactivity bound that starts at the first EOF and that data in the remaining direction refreshes.

## 2. Verification

- [x] 2.1 Add `{:teals, "~> 0.1", only: :test}`.
- [x] 2.2 On a real `Teals.Ranch` listener with `Teals.Cowboy.StreamHandler`, verify with the unchanged pinned raw SFTP connection (`tls.Conn.CloseWrite`, as the incus CLI) an SFTP-like exchange in which the backend reads to EOF after the client's `close_notify` and then writes a multi-chunk answer that the client receives in full before the server's `close_notify`, with admission released.
- [x] 2.3 On `Teals.Ranch`, verify simultaneous large upload and echo and that the unchanged pinned pkg/sftp client exchanges binary file packets through an instance upgrade.
- [x] 2.4 Verify on Unix/TCP that a direction still moving data after the other's EOF is not cut at the drain bound, that a caller quiet for longer than the drain bound before half-closing still receives the answer, and that a silent half-closed exchange still ends at it.
- [x] 2.5 Verify that `ranch_ssl` behaviour is unchanged: the existing raw upgrade suite passes, and the pinned raw connection's `close_notify` still ends both directions and releases admission.

## 3. Documentation and checks

- [x] 3.1 Document the supported transports, half-close and the drain bound in `docs/gateway.md`, add the CHANGELOG entry and run `mise run check` and `mise run check:reference`.
