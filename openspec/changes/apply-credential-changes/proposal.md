# Proposal

## Why

A host changes its client certificate, trusted CA or server fingerprint to stop the old one from being used. Two paths of the HTTPS client did not follow such a change:

- **Client certificate.** Only GET and HEAD through a connection pool read the files for each request. Every other connection gave `:ssl` the file paths, and OTP keeps decoded files in a cache that it checks every two minutes. The old certificate stayed in use until then, and without a time limit when the new files carried an older modification time.
- **Trust.** With a server that negotiates TLS 1.2 and resumes sessions by ID, a new connection could resume a session from before the change. OTP does not check the server's certificate again on a resumed session, and its choice of session does not consider the CA or the fingerprint. Servers written in Go, Incus among them, do not resume these sessions, and Incus accepts only TLS 1.3 by default.

Giving `:ssl` paths had a third effect: when the certificate file was missing, empty or half written, OTP connected without a client certificate instead of failing.

## What Changes

- Every new HTTPS connection reads the certificate, key and CA files itself and gives `:ssl` their content, as pooled reads already did.
- Files that cannot be used, or a key that does not match the certificate, are refused before a connection is opened.
- TLS sessions are not resumed.

## Capabilities

### Modified Capabilities

- `incus-client`: the new requirement "Credential changes apply to new connections".

## Impact

- `Opsmaru.Incus.Transport.open/2` and the TLS options in `Opsmaru.Incus.Connection`. No public function, wire request or error kind changes.
- Buffered requests, transfers, raw channels, WebSockets and all gateway relays open through `Transport.open/2`.
- Each connection that is not pooled spends more time preparing its options: about 0.3 ms with a P-256 key, 0.8 ms with RSA 2048 and 3.2 ms with RSA 4096 on the development Mac.
- Certificate and key files are limited to 1 MiB and 256 certificates each, as CA files already were.
