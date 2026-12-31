# Changelog

## Unreleased

## 0.2.15 — 2026-12-31

A plan for a new instance now reports the size of its root disk, or that it is
not known. So a host can limit disk space before anything is created.

```elixir
{:opsmaru_incus, "~> 0.2.15"}
```

**What a host may have to change:** `effects["limits"]` of every plan has the new
key `disk_bytes`. A host that accepts only the keys it knows has to add it first.

### Added

- **The disk size of a planned instance.** The effects of an
  `Opsmaru.Incus.Operations.InstancePlan` now report `disk_bytes` next to `cpu`
  and `memory_bytes`. It is the size that the root disk states. Without one it is
  `nil`, which means "not known", and never 0 or a default. Plans and their
  digests do not change.

- **`InstancePlan.limits/1`** gives the same three amounts for an instance that
  exists already, from the instance as Incus answers it. See "Disk size" in
  `docs/incus-operations.md` for what the amount does not cover, such as attached
  volumes. Tested with fixtures and the pinned Go size parser, not yet against a
  real Incus.

## 0.2.14 — 2026-12-29

Security release for hosts that reach Incus over HTTPS. It requires a fixed
Mint, and a changed certificate, CA file or `fingerprint` now applies to the
next connection of every kind. Unix socket connections use no TLS, so the
certificate changes below do not affect them.

```elixir
{:opsmaru_incus, "~> 0.2.14"}
```

**What a host may have to change:**

- **Mint:** a host that pins Mint below 1.12.2 has to raise that pin.
- **`cacertfile`:** it should hold the certificate of the CA that issued the
  server's certificate. To accept only one server certificate, add its
  `fingerprint`. A file that holds only a server certificate issued by a CA is
  now refused, also for the right host. A `fingerprint` without a `cacertfile`
  is no replacement here: it works only when the server sends its certificate
  alone, without the CA's. For a server with a self-signed certificate nothing
  changes: use its `fingerprint` without a `cacertfile`.
- **Client certificate and key:** a missing or incomplete file is now an error,
  and so is a certificate and key that do not match. Replace each file in one
  step, by renaming a finished file into place. Calls made between the two
  replacements fail before a connection is opened, and the library does not
  retry them.

### Security

- **Mint 1.12.2 or newer is now required** (was `~> 1.11`). Mint before 1.12.0
  can skip the hostname check when the trust store holds a server's own
  certificate instead of a CA (CVE-2026-144982). This library's HTTPS client was
  affected with such a `cacertfile`. Mint 1.12.2 also limits the
  `content-length` a server can send (CVE-2026-155482).

- **A replaced client certificate now applies to the next connection.** Only
  pooled GET and HEAD requests did this before. Other requests, transfers, raw
  channels, WebSockets and gateway relays could keep presenting the old
  certificate for up to two minutes, or for longer when the new files had an
  older modification time.

- **A replaced CA file or a changed `fingerprint` now also applies to the next
  connection to a TLS 1.2 server.** Before, such a server could still be accepted
  under the old settings if it resumed an earlier TLS session. Incus uses TLS 1.3
  by default and is not affected when it is reached directly.

- **A client certificate file that is missing or incomplete is now an error.**
  Before, the connection was opened without a client certificate.

### Changed

- The client certificate and key files may be at most 1 MiB each, with at most
  256 certificates, as the CA file already was.
- TLS sessions are no longer resumed, so each new connection to a TLS 1.2 server
  does a full handshake.

Connections that are already open keep the certificate and trust they were
opened with. Close them if the old ones must stop being used at once. See
"Changing certificates" in `docs/incus-client.md`.

## 0.2.13 — 2026-12-27

A host can have an instance creation approved and then submit exactly what was
approved. The gateway now pings its WebSocket clients and closes those that
stop answering.

```elixir
{:opsmaru_incus, "~> 0.2.13"}
```

**For hosts that mount the gateway:** every WebSocket client now receives ping
frames, on by default. A client has to keep reading each of its connections and
answer a ping with the payload it carried, which most WebSocket libraries do by
themselves. The payload is `keepalive`, or `keepalive-<n>` after a message above
256 KiB. A host test that expects a quiet stream to carry no frame has to
change.

### Added

- **Exact plans for instance creation.** `Opsmaru.Incus.Operations.InstancePlan`
  resolves an `incus_instance_create` to a plan with a digest, without changing
  anything, and later submits exactly that plan. A moved image alias or an
  edited profile no longer changes what was approved. The optional host callback
  `image_source/2` lets a host plan from image remotes. `incus_instance_create`
  and the operation documents are unchanged. Tested against a scripted Incus and
  the pinned Go request types, not yet against a real Incus. See "Planned
  instance creation" in `docs/incus-operations.md`.

### Fixed

- **The gateway pings its WebSocket clients** (#113). It answered the pings of
  Incus itself and sent none, so official clients from 7.5 dropped a quiet
  event stream after 30 seconds. Every client now gets a ping each
  `ping_interval` (default 8 s, at most 10 s). WebSocket clients of the gateway
  must accept ping frames, as they must from Incus.
- **A client that vanished no longer holds its slot until `max_lifetime`.** The
  pings of Incus kept such an exec or events exchange alive. A client that
  stops answering is now closed after `ping_timeout` (default: the larger of
  120 s and `idle_timeout`) and reports `:idle`. A slow client that is still
  reading is not affected: one message above 256 KiB gives it `ping_timeout`
  for each 256 KiB. A client that is alive but reads nothing for that long,
  such as a shell held with Ctrl-S, is closed too.
- **A quiet console outlives `idle_timeout`** while its client answers pings.
  Incus does not ping consoles. The official `incus console` still ends at
  `idle_timeout`, because it never reads its control channel. See "Keepalive"
  in `docs/gateway.md`.

### Changed

- Upgraded the dev/test-only `tama_dex` dependency to `~> 0.3.0`. Its 0.3
  release renamed every `Tama.Dex` module to `TamaDEX` without compatibility
  aliases, so the test adapter, the cassette verification script and the
  client-only consumer check now use the new namespace. The
  `tama-operations/1` documents, the `mix tama.dex.cassette` command, the
  cassettes and the indexes are unchanged, and the package still never
  fetches tama_dex at runtime.

## 0.2.12 — 2026-12-09

### Added

- **Opt-in WebSocket receive backpressure.** Set
  `:websocket_backpressure` to `true` on the Incus connection to pause socket
  reads while decoded frames wait for a reader. Queue, message and stream
  limits still apply. Connections keep their existing behavior by default.

### Release

- Merging a `release/<version>` pull request into `main` now publishes the
  release, instead of pushing a `v*` tag. The release workflow runs on pushes
  to `main` and publishes only when the push is the merge of exactly one
  `release/<version>` pull request from this repository, `<version>` is the
  `mix.exs` version, and `CHANGELOG.md` has a dated, non-empty section for it.
  Once Hex serves the package and docs, it creates the tag `v<version>` at
  the merge commit and the GitHub Release with the tama-dex cassette. Pushing
  a tag by hand publishes nothing. A tag already at another commit stops the
  run before anything is uploaded. `.github/release-runbook.md` describes the
  process.

## 0.2.11 — 2026-12-04

The native gateway's raw SFTP/NBD relay works behind a host listener on
[`Teals.Ranch`](https://hex.pm/packages/teals) and keeps TLS 1.3
half-close, so a caller can end its writing with `close_notify` and still
receive the answer. Exec sessions open their control channel first. The
release is published through the upmaru organization's Hex workload
identity instead of a stored API key.

```elixir
{:opsmaru_incus, "~> 0.2.11"}
```

### Fixed

- **Raw SFTP/NBD upgrades on other Ranch transports and half-close.** The
  raw relay matched only `:ssl` and `:tcp` socket messages, so behind a
  Cowboy listener on `Teals.Ranch` it forwarded nothing and ended `idle`
  (`incus file push` moved 0 bytes). It now reads the caller socket's tags
  from the transport's `messages/0`. A caller's read EOF that leaves the
  socket writable (`ranch_tcp` FIN, teals's `{:teals_read_closed, socket}`
  for a TLS `close_notify`) ends only the client-to-backend direction: the
  backend sees EOF and its answer still reaches the caller. `ranch_ssl`
  behaviour is unchanged, because OTP `:ssl` ends the connection on
  `close_notify`.
- **Half-close drain no longer cuts an active direction.** After one
  direction ended, the other was cut a fixed `min(connection timeout,
  idle_timeout)` after that EOF even while it was still moving data. That
  bound is now one of inactivity, starting at the first EOF and refreshed
  by data; `idle_timeout`, revocation and `max_lifetime` still apply.
- **Exec opens its control channel first.** `Session.exec/3` (and with it
  `collect/4`, `run/7` and the exec operation) opened the `control`
  WebSocket after fds 0 to 2. Incus starts the command once the stdio
  channels connect, so a quick command could end the operation before
  `control` joined, failing the session with `Only running operations can be
  connected` or a closed channel. It now opens `control`, then 0, 1 and 2,
  as the pinned `ExecInstance` does.

### Release

- The publish workflow publishes to Hex through the upmaru organization's
  workload identity instead of a stored `HEX_API_KEY`: the job exchanges its
  GitHub OIDC token for a short-lived token that can only publish
  opsmaru_incus. The identity accepts only `release.yml` in the `release`
  environment, so the workflow is now `.github/workflows/release.yml` and
  runs in `release` (it was `publish.yml` in `hex`). `mix hex.publish
  --wait` stages the package and docs, shows the approval URL (also as a
  notice and in the run summary) and waits for an owner's approval. The
  release-state and wait scripts now read only Hex's public release endpoint
  and need no credentials, and `test/release_scripts_test.exs` checks that
  they never send one.

## 0.2.10 — 2026-11-24

A host that mounts the gateway can observe every exchange it relays,
including SFTP/NBD tunnels and WebSockets that never reach its Plug
telemetry, and requests the gateway refuses.

```elixir
{:opsmaru_incus, "~> 0.2.10"}
```

### Added

- **Gateway exchange telemetry.** With `:telemetry` present and a handler
  attached, the gateway emits `[:opsmaru_incus, :gateway, :exchange, :start]`
  and exactly one `[:opsmaru_incus, :gateway, :exchange, :stop]` for each
  native HTTP request, locally served discovery or trust action, WebSocket
  and SFTP/NBD upgrade, and pre-admission refusal. The stop event comes from
  a per-exchange observer process, so a relay killed for revocation, a
  deadline or a lost caller still reports its duration, body bytes in each
  direction, the status sent, how the request was admitted, the `Failure`
  outcome and a closed `reason`. Its handlers never run in a process holding
  a backend socket. Metadata carries the canonical path, native
  project/target selection, operation ID, peer address and the SHA-256
  fingerprint of a presented client certificate; it never carries headers,
  the raw query, secrets, bodies, frames, the host's grant or `host_config`.
  `:telemetry` is a new optional dependency (`~> 1.3`), already present in
  every Plug host; client-only consumers compile without it, and no process
  or table exists while no handler is attached. The library still writes no
  log and attaches no handler. See "Exchange telemetry" in docs/gateway.md.
  This adds fixture and isolated-consumer evidence only: no real-Incus,
  gateway acceptance or Macus hardware evidence, and no
  `priv/incus/coverage.json` change.

### Fixed

- **Active one-way gateway WebSockets stay open.** Cowboy's frontend idle
  timer counts only frames received from the caller, so it closed a native
  gateway WebSocket (close code `1000`) while the backend was still sending
  output to a quiet caller, such as an exec stdout channel during a long
  upload. The gateway now disables that timer for native WebSockets; the
  relay watchdog still enforces `idle_timeout` across both directions and
  `max_lifetime`. This has fixture evidence only; live validation against
  Incus is still pending.

## 0.2.9 — 2026-11-22

The standard `incus` client can manage projects, storage, networks and backups
through the gateway.

```elixir
{:opsmaru_incus, "~> 0.2.9"}
```

### Fixed

- **Gateway advertises the extensions of routes it already relays.**
  The pinned native client refuses a command when the server does not
  advertise its extension. The gateway relays every `/1.0/*` HTTP route it
  does not own, but its allowlist named only a handful of extensions, so
  projects, storage, networks, all-projects listings, backups and many
  instance, file, copy and image options failed through it
  (upmaru/opsmaru-incus#94). `Opsmaru.Incus.Gateway.Identity` now allows 77
  more plain-HTTP extensions, plus `console_force`,
  `container_snapshot_stateful_migration` and
  `storage_api_remote_volume_snapshot_copy` when the WebSocket adapter is
  present. Each is still advertised only when the verified backend reports it
  and the host approves it. Clustering, `certificate_token`, `metrics`,
  `project_access`, `instance_access` and `console_vga_type` stay hidden;
  docs/gateway.md lists the reasons. Consumers that keep their own allowlist
  (such as Macus's `config :macus, Macus.Proxy, api_extensions`) can only
  advertise what `supported_extensions/0` returns and must add the entries
  they want.

## 0.2.8 — 2026-11-22

`incus query` reads work through the gateway.

```elixir
{:opsmaru_incus, "~> 0.2.8"}
```

### Fixed

- **Gateway answers `incus query` reads it serves itself.**
  `incus query` always sends a JSON body; without `--data` it is `""`. The
  gateway refused any body on anonymous discovery (`/`, `/1.0`) with
  "Discovery does not accept a body", and any non-object body on certificate
  reads with "Invalid certificate body", so `incus query REMOTE:/1.0` from an
  untrusted client and `incus query REMOTE:/1.0/certificates` failed with 400
  (upmaru/opsmaru-incus#91). Native Incus ignores the body on these routes.
  The gateway now treats an empty body, JSON whitespace, `null` or `""` as no
  body on discovery and on certificate list, get and delete, within the same
  size and time limits. Certificate creates and updates still require a JSON
  object, and any other discovery body is still refused. Requests the gateway
  relays to Incus were never affected.
- **SimpleStreams delta downloads report a consistent deadline.**
  When a delta conversion ran out of the download's deadline,
  `Opsmaru.Incus.SimpleStreams.image_file/4` returned either `:deadline` or
  `:adapter_deadline`, depending on which of two timers guarding the same
  deadline fired first. It now always returns `:deadline`, as a download
  without a delta does. The delta adapter's cleanup still receives
  `:deadline`, and OCI adapter calls keep `:adapter_deadline`.

## 0.2.7 — 2026-11-21

`incus launch` works through the gateway.

```elixir
{:opsmaru_incus, "~> 0.2.7"}
```

### Fixed

- **Gateway allowlist covers `incus launch`.**
  `Opsmaru.Incus.Gateway.Identity` now lists `instance_create_start` in its
  conservative extension allowlist. It is the `start` field of the
  `POST /1.0/instances` body, which the gateway already forwards unchanged,
  and it remains advertised only when the verified backend supports and the
  host approves it. The pinned native client always sends `start: true` for a
  launch and, when the extension is not advertised, follows with its own
  start request. The backend had already started the instance, so every
  `incus launch` through the gateway created and started the instance and
  then failed with "The instance is already running"
  (upmaru/opsmaru-incus#88). Consumers that keep their own allowlist (such as
  Macus's `config :macus, Macus.Proxy, api_extensions`) must add the same
  entry.

## 0.2.6 — 2026-11-21

The standard `incus` client can list instances through the gateway.

```elixir
{:opsmaru_incus, "~> 0.2.6"}
```

### Fixed

- **Gateway allowlist covers the pinned client's instance listing.**
  `Opsmaru.Incus.Gateway.Identity` now lists `api_filtering` and
  `instance_get_full` in its conservative extension allowlist. Both are
  query-parameter features on instance routes the gateway already forwards
  unchanged, and both remain advertised only when the verified backend
  supports and the host approves them. Without `api_filtering`, the pinned
  native client refused the remote with a missing-extension error; without
  `instance_get_full`, its default `list` fell back to state, snapshot and
  backup reads, stopped at the unadvertised `container_backup` extension,
  and silently dropped every instance (upmaru/opsmaru-incus#85). Consumers
  that keep their own allowlist (such as Macus's
  `config :macus, Macus.Proxy, api_extensions`) must add the same two
  entries.

## 0.2.5 — 2026-11-21

The transfer record in the package can be verified against the files it ships.

```elixir
{:opsmaru_incus, "~> 0.2.5"}
```

### Fixed

- **Transfer record carries verifiable digests for amended files.**
  `priv/incus/transfer.json` now records an `amended_sha256` and a
  one-sentence `amendment` for each destination that changed locally after
  the transfer, leaving `source_sha256` and `transferred_sha256` as the
  unchanged historical record of the transfer. Consumers that verify the
  shipped bytes should compare against `amended_sha256` when present and
  `transferred_sha256` otherwise. A new test, `test/transfer_record_test.exs`,
  checks every `files` entry against the shipped bytes, so a later edit must
  update the record deliberately instead of drifting silently, as the stale
  digest for `priv/notices/INCUS-NOTICE.md` did (upmaru/opsmaru-incus#82).

## 0.2.4 — 2026-11-19

Standard Incus clients can copy custom volumes and images to and from a
gateway-fronted server, and the copy and move argument structs map field for
field to the native client options.

```elixir
{:opsmaru_incus, "~> 0.2.4"}
```

### Added

- **Copy and move argument structs.** `Opsmaru.Incus.ClientArgs` maps the
  pinned `ImageCopyArgs`, `InstanceCopyArgs`, `InstanceSnapshotCopyArgs`,
  `StoragePoolVolumeCopyArgs` and `StoragePoolVolumeMoveArgs` field for field
  to the options of `Images.copy/4` and `Copy.instance/4`, `snapshot/5`,
  `volume/6` and `move_volume/5`. `fields/1` lists each field with its Go type,
  and `options/2` turns a Go-shaped value into options, leaving Go zero values
  unset. A reflection oracle checks the field sets against the unchanged
  structs, and the copy differentials now derive their Elixir options through
  `options/2`. The five declarations move from missing to partial in
  `priv/incus/coverage.json` (1244 partial, 36 missing, `complete_port` still
  false).
- **Volume copy through the gateway.** The gateway can advertise
  `storage_api_local_volume_handling` and `storage_api_remote_volume_handling`
  when its WebSocket adapter is present and the host approves them. Standard
  Incus clients can then copy custom storage volumes to and from a
  gateway-fronted server in relay, pull and push modes, as they already copy
  instances and snapshots. Before, the pinned client refused every volume copy
  through the gateway because these extensions were filtered out.
- **Image copy through the gateway.** The gateway can advertise
  `images_push_relay`, so a client can push an image from a gateway-fronted
  server. A new optional host callback, `admit_image_secret/2`, lets the host
  admit another Incus server to the exact routes it uses with an image secret:
  reading and exporting the image when it pulls from the gateway, and uploading
  and waiting when it pushes into it. Requests carry a new `image` field naming
  the route, fingerprint and secret. The host must verify the secret against
  the backend's pending image operation, because the backend trusts the
  gateway's connection and does not check it. A server admitted this way can
  upload only the image itself: a JSON image request in its place is refused
  before it reaches the backend. Hosts without the callback keep
  refusing these routes. In every case the Incus servers move the data; the gateway advertises
  only its approved address and certificate.

## 0.2.3 — 2026-11-18

Unix-socket requests send the same `Host` header as Incus's own client, so
servers that validate it accept relayed gateway traffic.

```elixir
{:opsmaru_incus, "~> 0.2.3"}
```

### Fixed

- **Unix socket host.** Requests over a Unix socket send `host: unix.socket`,
  as Incus's own Go client does, instead of `host: unix.socket:0`. This covers
  typed client requests, transfers, WebSocket and raw upgrades, and every
  gateway relay (HTTP, WebSocket and SFTP/NBD). Incus accepted the old value,
  but servers that validate the port, such as Cowboy, rejected it with 400.
  HTTPS connections are unchanged.

## 0.2.2 — 2026-11-18

A gateway on loopback or a private network can advertise its own local
addresses, so standard Incus clients reach it through a `localhost`, LAN or
single-label origin.

```elixir
{:opsmaru_incus, "~> 0.2.2"}
```

### Added

- **Local gateway identity.** `Gateway.new!/1` takes `identity_scope: :local`
  for a gateway that listens on loopback or a private network. Its host
  identity may then advertise loopback and private-network addresses,
  `localhost` and single-label names, as native Incus does for
  `core.https_address`. The default `:public` scope is unchanged, and both
  scopes still refuse unspecified, link-local, multicast and reserved
  addresses, socket names and paths.

### Release

- The publish workflow's Hex approval link now ends its message, so
  terminals no longer take a following `;` or `,` into the link.

## 0.2.1 — 2026-11-17

Standard Incus clients can enroll through the gateway with a trust token.

```elixir
{:opsmaru_incus, "~> 0.2.1"}
```

### Fixed

- **Official token enrollment.** The gateway accepts the request
  `incus remote add NAME TOKEN` sends: a `trust_token` beside the zero-valued
  certificate fields, including an empty `type`. Native Incus ignores every
  field but the token when redeeming it, so hosts now receive these requests
  instead of a 400. Restricted, project, non-client and token-issuing claims
  are still refused, and an empty type without a token stays a 400. The
  pinned-client enrollment drivers now send exactly the CLI's request.

### Release

- The publish workflow waits for the Hex owner approval of a staged release,
  bounding each Hex request, instead of failing and needing a rerun. It runs
  first on the `v0.2.1` tag. `test/release_scripts_test.exs` drives its Hex
  scripts against a fake Hex API: live, staged, approved, rejected and
  missing states, the approval notice, repeated read failures, missing docs
  and the wait timeout.

## 0.2.0 — 2026-11-16

opsmaru_incus now publishes its operations as `tama-operations/1` documents,
the profile [tama-dex](https://hexdocs.pm/tama_dex) indexes, and offers the
native client API beside the composite operations. See
`docs/incus-operations.md`.

```elixir
{:opsmaru_incus, "~> 0.2.0"}
```

### Added

- **Composite document.** `Opsmaru.Incus.Operations.Composite.openapi/0`
  returns the 32 composite operations as a `tama-operations/1` document
  (source `opsmaru_incus`), mapped field for field from the descriptors.
- **Native operations.** `Opsmaru.Incus.Operations.Native.openapi/0` returns
  274 native client methods as a second document (source
  `opsmaru_incus_native`), with operation IDs `incus_native_<snake_method>`.
  It is generated from the verified `methods.json` and `models.json` by
  `mix opsmaru.incus.native`; the pinned upstream `rest-api.yaml` supplies
  descriptions only and is not shipped.
  - Scopes are separate and never implied by the composite ones:
    `incus.native.read`, `incus.native.write`, `incus.native.delete` and
    `incus.native.admin`.
  - Every `DELETE` and `PUT` is destructive and requires `confirm` to repeat
    its target.
  - `Native.unavailable/0` lists the 33 methods that are not exported:
    interactive channels, binary transfers, and calls that select another
    backend or carry credentials. Body fields that could do so are removed
    from every exported schema.
- **Native execution.** `Operations.Native.run/3` applies the composite trust
  model (scope, schema, confirmation, restricted config, host `binding/2` and
  `authorize/3`) and then makes one native call. Background operations return
  their identity without waiting, a lost response is reported as `uncertain`
  and nothing is retried. Native success is never client evidence.
- **Release cassette.** Each release also publishes a tama-dex cassette,
  `opsmaru_incus-<version>.tama-cassette`, holding both documents, as a GitHub
  Release asset with its SHA-256 and a build provenance attestation. It is
  not part of the Hex package, and tama_dex is only a development dependency.
- **Optional HTTPS connection pool.** A host can start
  `Opsmaru.Incus.ConnectionPool` in its own supervision tree and pass
  `pool:` to `Connection.https!/2`. Buffered GET and HEAD requests then reuse
  verified sockets, keyed by owner, origin, credentials, trust and
  authentication requirement. It needs `{:nimble_pool, "~> 1.1"}` in the host;
  nothing starts unless the host starts it, and connections without `pool:`
  behave as before. This first slice pools only verified HTTPS buffered
  reads: mutations, Unix requests, gateway relays, streams and upgrades still
  open fresh connections. See `docs/incus-client.md`.

### Changed

- **Request-context cancellation is event-driven.** Request guards, channel
  watchers, `Operation.wait/2`, host adapter calls and SFTP sessions are
  notified of cancellation, owner exit and deadline instead of polling every
  20 ms. `RequestContext.status/1` and `check/1` and the reported outcomes are
  unchanged.
- **Operations module layout.** The 32 composite operations move from
  `Opsmaru.Incus.Operations` to `Opsmaru.Incus.Operations.Composite` (`all/0`,
  `describe/1`, `run/3`, `unavailable/0`, `scopes/0`, `fetch/1` and
  `output_schema/1`), with their implementations under `Composite.*`.
  `Opsmaru.Incus.Operations.Native` is the namespace for the native client
  operations. Shared infrastructure (`Operations.Host`, descriptors, schemas,
  results and evidence) stays under `Opsmaru.Incus.Operations`. Operation
  names, schemas, the `describe/1` data and `coverage.json` are unchanged.

- **Package contents.** The `priv/incus` files are listed one by one. The
  package gains `native-operations.json` and `native-policy.json` and never
  contains `rest-api.yaml`.
- `Opsmaru.Incus.Operations.Schema` resolves `$ref` into shared components and
  accepts the `number` type.

### Deprecated

- The 0.1.0 functions on `Opsmaru.Incus.Operations` are deprecated delegates
  to `Opsmaru.Incus.Operations.Composite`. They return exactly what
  `Composite` returns, warn at compile time and are removed in 0.3.0.

## 0.1.0 — 2026-11-11

First release of `:opsmaru_incus`, the portable native Incus library used by
Macus and central Opsmaru, published to Hex under the Apache-2.0 licence. Hex
is the only distribution route; Git revision pins are no longer documented.

```elixir
{:opsmaru_incus, "~> 0.1.0"}
```

### Included

- **Native Incus client** (`openspec/specs/incus-client`, `embedded-service`):
  explicit Unix-socket and verified HTTPS connections passed on every call,
  native routes, queries, ETags, errors, operation identity and
  streaming/upgrade semantics, and no replay of a possibly accepted mutation.
  It is a pure library with no application callback.
- **Shared Incus operations** (`openspec/specs/incus-operations`): 32
  agent-facing `incus_<resource>_<verb>` operations with JSON schemas, scopes
  and destructive-confirmation rules, run synchronously through the client.
  Hosts choose how to expose them. See `docs/incus-operations.md`.
- **Embeddable native gateway** (`openspec/specs/incus-gateway`): a host
  mounts it in its own Plug/Cowboy server under its own policy. It relays
  native HTTP, WebSockets (exec, console, events, operations) and SFTP/NBD
  upgrades on the host listener. It mediates gateway identity and trust,
  admits operation-scoped migration peers, and supports relay/pull/push
  instance and snapshot copy at pinned Incus v7.0.1 client parity. `plug` and
  `cowboy` stay optional, so client-only consumers compile without them. See
  `docs/gateway.md`.

### Fixed before release

- `incus_instance_exec` wrote all stdin before reading any output. A command
  that echoes its input could fill the bounded output frame queue (64 frames)
  first and lose its output and exit status. `Session.collect/4` now accepts a
  `:stdin` option that writes input while both outputs drain, and the
  operation uses it.

### Packaging

- Apache-2.0 `LICENSE` and `NOTICE`; upstream Incus, pkg/sftp and Macus
  notices ship in `priv/notices`.
- The package contains `lib`, the compile-time `priv/incus` data, the notices,
  `README.md` and `CHANGELOG.md`. `mise run check:consumer` now builds this
  package and verifies it in fresh host and client-only consumers.
- A `v*` tag publishes the package and docs through GitHub Actions.
- The development lockfile moves to cowlib 2.22.0, cowboy 2.21.0 and
  plug_crypto 2.2.1 for published security advisories. The package's version
  ranges already allow these, so consumers pick them up by updating their own
  lockfiles.

### Evidence and limits

- **Client coverage is partial.** `priv/incus/coverage.json` maps the
  pinned Incus v7.0.1 Go client: 1239 declarations are partial, 41 are missing,
  and `complete_port=false`. This release does not claim complete client
  parity.
- **Gateway evidence** is recorded per class in `docs/gateway.md`: portable
  fixtures and pinned-CLI conformance, the package consumer build on Linux
  and macOS, and an isolated real-Incus run (28 of 35 cases on 2026-11-09).
- **Accepted native limitations:**
  - Snapshot `move` with the pinned v7.0.1 CLI fails natively with
    `400 Invalid instance name`, and the gateway preserves that failure.
  - Live NBD is `unrun` and is planned for a later revisit.
- **Not covered here:** installed-host and Macus hardware acceptance belong to
  the consuming host. Production trust storage and issuance, host
  authorization policy, restricted certificates and asynchronous certificate
  tokens are host-owned or unsupported.
