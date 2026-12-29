# Tasks

## 1. Client

- [x] 1.1 Open every HTTPS connection from a snapshot of the certificate, key and CA files, and remove the variant that passes file paths.
- [x] 1.2 Set `reuse_sessions: false` for every HTTPS connection.

## 2. Verification (fixtures only)

- [x] 2.1 Replaced files, new and older: buffered GET and POST without a pool, POST with a pool, a transfer, a raw channel, a WebSocket and the gateway's HTTP, WebSocket and raw relays present the new certificate; channels that were open stay usable.
- [x] 2.2 A TLS 1.2 server is refused after the CA file or the fingerprint changed, with and without a pool.
- [x] 2.3 Mismatched, missing, empty, cut, encrypted and doubled files are refused before a connection is opened, on every kind of call, without path or key material in the error.
- [x] 2.4 Files with Ed25519, RSA and P-384 keys, a chain, certificate and key in one file, and connections with only a CA or only a fingerprint take effect on the next connection.
- [x] 2.5 A mutation after a rotation that loses its response is sent once.
- [x] 2.6 Each test of 2.1 to 2.5 fails when the fix it covers is taken out.

## 3. Documentation and checks

- [x] 3.1 Describe credential changes and open connections in `docs/incus-client.md` and the `Connection` moduledoc, add the changelog entry, and run `mise run check`.
