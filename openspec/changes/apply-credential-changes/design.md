# Design

## Decision 1: one way to read credentials

`ConnectionPool.TLS.snapshot/1` already reads the three files with a size limit, and `options/2` decodes them and checks that key and certificate belong together. `Transport.open/2` now uses the same two functions, and the variant that passed paths is removed. A second way to read credentials would let the two drift apart again.

Alternatives:

- **Clear OTP's file cache before connecting** (`:ssl.clear_pem_cache/0`). The cache belongs to the whole VM, so this would slow every other TLS user in the host.
- **Switch OTP's file cache off** (`bypass_pem_cache`). This is a setting of the `:ssl` application, which belongs to the host, and it would keep the fallback to no client certificate.

## Decision 2: do not resume sessions

`reuse_sessions: false` is set for every HTTPS connection. The alternative was to clear stored sessions when a CA or fingerprint changes. The library keeps no state between requests, so it does not know that a file changed, and OTP has no public function to remove the sessions of one host.

The option has no effect on TLS 1.3, where the library never enabled session tickets. A TLS 1.2 server that resumed sessions now does a full handshake for each connection. The pool still saves handshakes for reads.

## What is accepted

Measured with 31 kinds of certificate and key files against an OTP server, comparing file paths with the snapshot:

| Files | Paths | Snapshot |
| --- | --- | --- |
| EC P-256, P-384, P-521, Ed25519, Ed448, RSA, RSA-PSS; PKCS #8, PKCS #1 and SEC 1; `EC PARAMETERS` before the key; certificate and key in one file; text around the PEM; CRLF; leaf followed by intermediates | work | work |
| Encrypted key, two private keys, key of another certificate, intermediate before the leaf, missing, empty or cut key | connect, then fail | refused before connecting |
| Certificate file missing, empty, a directory, or cut in the leaf or an intermediate | connect **without a client certificate** | refused before connecting |
| Certificate file over 1 MiB | works | refused before connecting |

Encrypted keys never worked, because a connection has no password option. The size limit stays: it bounds what one request can read, and the CA file has had it from the start.

A file cut exactly between two certificates is valid PEM and cannot be recognised as incomplete. Hosts should replace each file in one step, by renaming.

## Failures

The refusal happens in `Transport.open/2`, before a socket exists. Buffered requests and transfers report `:connection`, also for mutations, because nothing was sent. Raw channels report `:upgrade_failed` and WebSockets `:websocket_upgrade`, as for any connection that cannot be opened. The reason is dropped where it is caught, so neither paths nor key material reach an error. There is still no retry.

Open connections are not touched. Closing them when a file changes would end transfers and consoles that the host may want to finish; a host that needs that closes them itself.
