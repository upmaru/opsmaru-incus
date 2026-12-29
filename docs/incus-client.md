# Public portable Incus library

The library is usable without application startup, SQL, Macus, Swift or a
central service. Fixture-tested slices are listed below. This is **not a
complete Incus client port**: `priv/incus/coverage.json` records every pinned
reference declaration and keeps missing coverage visible (`complete_port=false`).

Task 3.9 now closes on verified REST endpoint/method, streaming/upgrade and
consumer-required client behavior, independently of Go declaration parity.
That behavioral inventory is still incomplete; neither task completion nor a
successful MCP tool would establish complete declaration coverage.

| Public API | Contract |
| --- | --- |
| `Opsmaru.Incus.Context.new!/1` | Host-supplied owner, verified identity, local readiness and private state/capability references; no provisioning or token verification |
| `Connection.unix!/2`, `https!/2` | Passive immutable connection values; explicit project/member and resource budgets |
| `Incus.connect/2` | Explicit authorized discovery; native version and extensions, bound connection/context |
| `Discovery.connection_info/1`, `clustered?/1`, `agent?/1`, `require_authenticated/2` | Authorized passive discovery helpers and immutable native authenticated requirement; advertised addresses remain metadata |
| `Incus.project/2`, `member/2` | Immutable native project/target selection |
| `Incus.has_extension?/2`, `require_extension/2` | Explicit discovered extension checks |
| `Incus.call/4`, `methods/0` | Native method names, native string-key argument map, `body:` and `etag:`; missing names fail explicitly |
| `Incus.raw_query/3`, `/4`, `/5` | Low-level native JSON envelope; no typed-parity claim |
| `NativeConfig.from_json/3` | Explicit ConfigMap/DevicesMap JSON coercion and existing-key merge, with byte/type bounds; no YAML parser |
| `Model.decode/2`, `encode/1` | Pinned native field schemas, preserving null/unknown fields without atom creation |
| `FileHeaders.parse/1` | Pure bounded native header defaults, signed ownership/overflow and base-zero permission-mode semantics; first duplicate wins |
| `NativeConfig.from_yaml/3` | Strict-subset ConfigMap/DevicesMap YAML (`NativeYaml`): every accepted document equals the pinned go-yaml v4 result, everything else is rejected. Supports one document of block/flow mappings with string keys, go-yaml scalar resolution, anchors on scalars and block mappings, aliases and `<<` merges; rejects tags, directives, extra documents, other sequences, null/non-string keys, flow-collection anchors, date-like plain scalars and more than 100 aliases. Decoding runs in a bounded worker (2 s, heap cap) |
| `StatusError.new/2`, `error/1`, `status/1`, `match/2`, `check/2` | Pure bounded native status/message value with the pinned Go zero value and `net/http` status text; takes a preformatted message (no Go `fmt` verbs) and matches only a direct `%StatusError{}` (no `errors.As` unwrapping) |
| `Projections.filtered_server/1`, `logging_event/1` | Pure typed native server filter and logging/network-ACL/lifecycle/operation event records; bounded inputs, no log output; originals remain lossless |
| `Projections.filtered_server_yaml/1` | Byte-exact native `ServerFiltered.MarshalYAML` output (go-yaml v4 `yaml.Marshal`) for single-line printable strings and ASCII keys; other input is rejected rather than approximated |
| `Operation.add_handler/3`, `remove_handler/3`, `Migration.add_handler/3` | Native operation event handlers on an explicit, backend/identity-bound `EventListener`; final operations return no target or their native error; the caller owns listener lifetime |
| `Metadata.keys/3` | Pure bounded native configuration-key lookup with typed defaults, last-map-wins merge and native entity/group diagnostics; aliased string-key maps are validated |
| `URL.new/0`, `scheme/2`, `host/2`, `path/2`, `project/2`, `target/2`, `with_query/3`, `fragment/2`, `render/1` | Passive immutable bounded native URL values; escaped replacement path, appended duplicate queries and explicit rendering; never a verified connection |
| `Model.writable/1`, `active?/1`, `etag_values/1`, `ModelURL.resource/2`, `parent_snapshot_name/1`, `Status.string/1`, `final?/1`, `from_string/1` | 23 writable projections, nine native resource URL helpers, five ETag input tuples and pinned status semantics; original model remains lossless |
| `Images.import/4`, `download/4`, `copy/4` | Bounded unified/multipart binary handoff; `download(..., secret: token)` matches native private exports; pull/push and host-staged relay copies retain native operations |
| `ClientArgs.fields/1`, `options/2` | The pinned `ImageCopyArgs`, `InstanceCopyArgs`, `InstanceSnapshotCopyArgs`, `StoragePoolVolumeCopyArgs` and `StoragePoolVolumeMoveArgs` mapped field for field to the options of `Images.copy/4` and `Copy.*`; Go zero values are unset, an unsupported `Mode` or unknown field is rejected, and host decisions such as `approved_origin` never come from a struct |
| `ImageInstances.create/5`, `rebuild/6` | Local images or one approved verified HTTPS source; native alias/fingerprint/private token preparation; accepted target handle without replay |
| `Files.read/4`, `create/5`, `backup_import/3`, `backup_download/4` | Binary files, separate directory metadata, native UID/GID/mode parsing and backup headers |
| `Files.volume_read/6`, `volume_create/7`, `volume_delete/5`, volume/bucket backup helpers, `backup_stream/4` | Twelve native file/archive helpers have differential byte/header/query evidence; full option/platform/backend coverage remains separate |
| `Streams.metrics/2`, `network_acl_log/3`, `instance_logfile/4`, `instance_console_log/3`, `instance_template_file/4`, `create_instance_template_file/4`, `instance_debug_memory/4` | Native binary/text handoff to an acknowledged host sink or bounded source; no collector or implicit file writes |
| `Incus.sftp/2`, `nbd/3`, `volume_sftp/4`, `volume_nbd/5` | Native raw 101 byte channels matching the pinned `Get*SFTPConn`/`Get*NBDConn`; names are sent unchecked and consumers supply their SFTP/NBD implementation |
| `Incus.file_sftp/2`, `volume_file_sftp/4` | Shared SFTP session matching the pinned `GetInstanceFileSFTP`/`GetStoragePoolVolumeFileSFTP` (`pkg/sftp` v1.13.10) over the raw upgrade; volume extension, host identity/readiness and verified transport still apply |
| `SFTP.stat/2`, `lstat/2`, `read_dir/2`, `read_link/2`, `real_path/2`, `getwd/1`, `link/3`, `symlink/3`, `chmod/3`, `chown/4`, `chtimes/4`, `truncate/3`, `set_extended_data/3`, `stat_vfs/2`, `remove/2`, `remove_directory/2`, `rename/3`, `posix_rename/3`, `mkdir/2`, `mkdir_all/2`, `remove_all/2`, `glob/2`, `walk/3`, `has_extension/2`, `join/1`, `split/1`, `match/2` | The pinned `pkg/sftp` path and metadata calls and Go path helpers; pipelined requests from any process; possibly dispatched mutations are never replayed |
| `SFTP.extensions/1`, `open/2`, `create/2`, `open_file/3`, `close/1` | Go `Open`, `Create` and `OpenFile` (flags mapped like Go's `toPflags`), returning an `SFTP.File` bound to the session |
| `SFTP.File.read/2`, `read_at/3`, `write/2`, `write_at/3`, `seek/3`, `write_to/2`, `read_from/2`, `read_from_with_concurrency/3`, `stat/1`, `chmod/2`, `chown/3`, `truncate/2`, `set_extended_data/2`, `sync/1`, `name/1`, `close/1` | The pinned `*sftp.File`: cursor and positional I/O, pipelined reads, one-at-a-time writes, host sink/source transfers and Go's per-file lock; possibly accepted writes are never resent |
| `RawChannel.recv/2`, `send_data/2`, `shutdown_write/1`, `close/1` | Bounded binary duplex and native half-close |
| `Operation.raw/4`, `from_response/2`, `poll/1`, `wait/2`, `cancel/1`, `websocket/2` | Bound native handles and raw operation ETags; authoritative completion and supported cancellation |
| `Events.subscribe/2`, `next/2`, `send/2`, `close/1` | Native events through an owner-monitored bounded WebSocket queue; sending acknowledges the local write, not backend processing |
| `EventListener.open/2`, `add_handler/3`, `remove_handler/2`, `active?/1`, `send_event/2`, `wait/2`, `disconnect/1` | Explicit owner-bound callback listener; bounded capacity, sequential isolated callback workers, failure/lifetime cleanup and repeatable terminal result; local wait timeout does not disconnect or cancel work |
| `Response.metadata_as_map/1`, `metadata_as_string_slice/1`, `metadata_as_operation/1`, `metadata_as_model/2` | Explicit native typed metadata extraction, including initialized-empty map/slice behavior for null, defaults and float64 metadata semantics; original response remains lossless |
| `Tokens.certificate/1`, `cluster/1`, `encode/1` | Pure conversion of existing operation metadata and exact ordered JSON/base64 token formatting; tokens/addresses are privileged data, never provisioning or automatic connection targets |
| `SimpleStreams.new!/3`, `refresh/1`, `images/1`, `image/2`, `aliases/1`, `alias/3`, `alias_architectures/3`, `files/2`, `image_file/4`, `unsupported/2` | S12 certified: explicit verified HTTPS with an explicit server certificate, host-supplied architecture and immutable catalog; pinned projections, error text, per-file and combined fingerprint checks; optional host cache and delta adapters; no installed conversion or cache acceptance |
| `OCI.new!/5`, `resolve/3`, `image/2`, `image_file/3`, `unsupported/2` | S11 certified: explicit host-owned OCI adapter; passive construction with an explicit registry certificate, bounded immutable cache, pinned alias/image/unsupported projections, Go's `metadata.yaml` bytes and acknowledged binary output; no bundled host runner or installed conversion acceptance |
| `OCI.connection_info/1`, `http_client/1`, `http_request/4` | Native passive CA-configured metadata and bounded raw HTTP on an explicit verified HTTPS origin; no adapter/config origin inference, redirects or mutation replay |
| `Session.exec/3`, `console/3`, `input/2`, `output/3`, `control/2`, `resize/3`, `signal/2`, `exit_status/1`, `close/1` | Native operation channels and control messages; local closure does not cancel Incus |
| `Session.collect/4` | Creator-owned live noninteractive stdout/stderr sinks, optional concurrent finite stdin, aggregate output bounds, absolute collection deadline and authoritative operation/exit result; closes local channels without cancellation |
| `DynamicConsole.open/4`, `attach/1`, `detach/2`, `control/2`, `resize/3`, `close/1` | One accepted console operation/control connection, repeated owner-bound data attachments; bounded capacity/lifetime and no POST replay |
| `Copy.instance/4`, `snapshot/5`, `volume/6`, `move_volume/5` | Native writable configuration and explicit migration preparation; volume moves use one backend with destination `name`/`project`; accepted handles |
| `Migration.negotiate/5`, `relay/2`, `target/1`, `wait_target/2`, `cancel_target/1` | Explicit requests/origin and both accepted handles; bounded relay; explicit target completion/cancellation with source identity retained |

Copy options follow the pinned native argument types: instances accept `live`,
`instance_only`, `refresh`, `refresh_exclude_older` and `allow_inconsistent`;
snapshots accept `live`; volumes accept `volume_only`, `refresh` and
`refresh_exclude_older`. All three accept `name`, `mode` and the host-approved
origin. Unsupported option keys, duplicate keys and malformed option lists fail before I/O.
Migration negotiation accepts only unique `mode`/`approved_origin` options;
relay accepts only one `timeout`, and rejected relay options retain accepted handles.

Pure URL example (rendering exposes the value explicitly; Inspect is redacted):

```elixir
alias Opsmaru.Incus.URL
{:ok, url} = URL.path(URL.new(), ["1.0", "instances", "name/part"])
{:ok, url} = URL.project(url, "host-project")
{:ok, "/1.0/instances/name%2Fpart?project=host-project"} = URL.render(url)
```

Example conditional mutation and reconciliation:

```elixir
{:ok, profile} = Opsmaru.Incus.call(client, "GetProfile", %{"name" => "default"})
{:ok, writable} = Opsmaru.Incus.Model.writable(profile.metadata)
{:ok, updated} = Opsmaru.Incus.call(client, "UpdateProfile", %{"name" => "default"},
  body: writable, etag: profile.etag)

{:ok, accepted} = Opsmaru.Incus.call(client, "CreateInstance", %{}, body: native_instances_post)
{:ok, operation} = Opsmaru.Incus.Operation.from_response(client, accepted)
# Accepted is not completed. A deadline leaves this native handle available.
Opsmaru.Incus.Operation.wait(operation, timeout: 5_000)
```

JSON methods cover projects, profiles, certificates/access, instances/state/
snapshots, images/aliases, networks and their subresources, cluster members/
groups, storage pools/volumes/snapshots/buckets/keys/backups/bitmaps, operations,
metadata and warnings. Each declarative entry in `methods.json` runs the actual
unchanged official typed Go method and compares query, normalized native body,
ETag, response model, unsupported extensions and separate HTTP/native errors.
Bodies may contain future native fields; optional/null fields remain lossless.
Schemas alone do not establish all-field, helper or complete model parity.

Response fields retain native metadata, errors, ETags, HTTP/native status codes
and operation URLs. `async` means accepted. Possibly accepted mutations with a
lost/malformed response return `:uncertain` without retry. Polling or local
stream timeout never cancels an operation. Cancellation first polls
`may_cancel`, issues at most one DELETE and still requires reconciliation.
Readiness is a fast, local host callback, not a backend startup hook.

OCI construction is also passive. Supply a module implementing
`Opsmaru.Incus.OCI.Adapter` and an opaque host-owned configuration reference:

```elixir
oci =
  Opsmaru.Incus.OCI.new!(connection, context, MyHost.OCIAdapter, private_adapter_ref,
    certificate: registry_certificate_pem
  )
{:ok, %{alias: alias_model, image: image_model}, oci} =
  Opsmaru.Incus.OCI.resolve(oci, "library/alpine:latest@sha256:approved_digest", "container")
{:ok, cached} = Opsmaru.Incus.OCI.image(oci, alias_model.data["target"])
{:ok, sizes} = Opsmaru.Incus.OCI.image_file(oci, image_model.data["fingerprint"], %{
  metadata: metadata_sink, rootfs: rootfs_sink
})
```

`MyHost.OCIAdapter` is a host implementation, not a provided Opsmaru module.
The adapter receives the connection/context, normalized alias, unique call
identity and absolute monotonic deadline. A conversion request also carries
`metadata_yaml`: Go's exact `metadata.yaml` bytes, which the adapter packs
next to `config.json` in the metadata tarball. The optional `certificate:` is
Go's `TLSServerCert`: connection info reports it and targets receive it when
they pull from the registry. It does not change how this connection verifies
the registry. It owns verified registry TLS,
credentials, subprocesses and conversion files. Inspection JSON is capped at
the lesser of 1 MiB and `max_response_bytes`; cached images are capped at the
lesser of 128 and `queue_limit`. `resolve` returns a new immutable client cache.
The output emitter accepts `:metadata`/`:rootfs` chunks under `max_chunk_bytes`
and a combined `max_stream_bytes` budget, synchronously acknowledging each sink.
Both output sinks are currently required. Rejections stay sticky; a foreign
worker cannot emit output. Inspection uses `timeout`, conversion uses
`stream_timeout`, including time inside sinks. Cleanup adds at most
`min(timeout, 1_000)` milliseconds, kills stalled local callbacks and preserves
the primary result in a cleanup failure's privileged `response` field. Host
cleanup must independently stop/release all external resources by call identity
even if the local callback was killed mid-creation. Calls are never replayed.

The OCI oracle uses the unchanged pinned client with a fixture-only skopeo
stdout stub for alias/image projections and unsupported helper errors; it does
not run real skopeo, unpack an image, use root or contact a registry. Conversion
contents, actual registry TLS/authentication and external process/file cleanup
require separate installed-host-adapter acceptance. Connection info, origin
HTTP, disconnect and alias architectures have their own pinned comparisons;
S11 certification is described with image copy below, and S12 SimpleStreams
certification in its own section below.

HTTPS uses peer trust, hostname and certificate validity checks. Hosts select
CA and client certificate/private-key files, or an exact SHA-256 server pin.
A pin without a CA allows only matching self-signed/unknown-CA peers; combined
CA plus pin requires both. Keys are read only by an authorized connection.
Inspect and process status redact payloads, endpoints, identities and secrets;
raw maps/native metadata remain privileged values that hosts must not log.
No mutable global remote, trust generation, backend install or address fallback
exists. Migration pull/push requires the exact explicit HTTPS origin; advertised
addresses are not followed. Failures preserve accepted handles and backend data.

Connections optionally accept `require_authenticated: true`, the native
`X-Incus-authenticated: true` requirement on HTTP, transfers and upgrades.
This asks Incus to require backend authentication; it does not verify the
host's caller identity. The default is false and the flag remains local to
the explicit connection. Host readiness and authorization still precede I/O.

Image-based create/rebuild requires `approved_origin:` for a remote source,
before generating a private-image token. A subsequent target failure retains
the token operation response for reconciliation. Local images and native
Incus HTTPS, OCI and SimpleStreams sources are covered.

The package requires Mint 1.12.2 or newer; this repository locks Mint 1.12.2,
hpax 1.1.1 and MintWebSocket 1.0.5. HTTP requests have
connection/send/receive deadlines and header/body budgets. Transfers use bounded
binary chunk enumerables and acknowledged sinks, covered by a total deadline.
Stream actors monitor the owner, limit lifetime, message/frame/byte queues and
close sockets on errors or local close. Overflow is visible; reconcile against
operation polling. Optional host concurrency supervision rejects capacity with
no pending queue or replay. A local success is never hardware acceptance.

Private image exports preserve the pinned `setQueryParam` double form encoding
for unusual token characters. Ordinary token values are unaffected. The client
uses only its explicit connection, with no `/dev/incus/sock` fallback. Image
sinks/options are validated before I/O. Raw upgrade names are escaped and sent
unchecked, like the pinned helpers; only the pinned extension guards and the
boolean `reuse`/`writable` types are checked first. Instance and storage SFTP
and NBD, with `reuse` and `writable`, have unchanged typed-method comparisons
over Unix and HTTPS; coalesced bytes use independent preservation fixtures.

`NativeConfig.from_json/3` is an explicit native normalization step. Model
validation still expects string-valued known config/device fields and preserves
unknown/null fields; normalizing a separate value does not mutate the model.
JSON numbers follow Go float64 precision and shortest formatting. At positive
2^63, the pinned Go conversion differs on ARM64 versus AMD64; this helper
matches the native result on those platforms. YAML and other architecture
acceptance remain outside this verified JSON slice.

Dynamic console example, after the host authorizes native console access:

```elixir
{:ok, console} = Opsmaru.Incus.DynamicConsole.open(client, "instance", %{},
  max_attachments: 2)
{:ok, data} = Opsmaru.Incus.DynamicConsole.attach(console)
Opsmaru.Incus.WebSocket.send_frame(data, {:binary, host_input})
Opsmaru.Incus.WebSocket.recv(data, 1_000)
Opsmaru.Incus.DynamicConsole.resize(console, 80, 24)
Opsmaru.Incus.DynamicConsole.detach(console, data)
Opsmaru.Incus.DynamicConsole.close(console)
# console.operation remains available for native completion/reconciliation.
```

Recognized child-channel failures are forwarded to the creating host as
`{:dynamic_console, console.pid, {channel.ref, :error, error}}`. The error keeps
the exact cause and accepted operation response for reconciliation, even when
the host was not waiting in `WebSocket.recv/2`. Unknown references are ignored;
control-channel termination releases remaining local attachments and data
failure does not automatically cancel the backend operation.

`recv/2` waits for the channel's own answer: a frame, `:eof`, or `:deadline`
from the channel's read timer (`min(timeout, connection timeout)`). A busy channel
delays that answer rather than producing a false closure, and no late reply can
reach a caller that has stopped waiting. The wait stays bounded by the channel's
lifetime, request context, owner and write guards; `:channel_closed` means the
channel process has ended.

Remote WebSocket close frames emit `{channel.ref, :eof}` once to their owner while
queued tail frames remain available through `recv/2`. Dynamic consoles forward
this as `{:dynamic_console, console.pid, {channel.ref, :eof, console.operation}}`.
Control EOF promptly closes the local console and its data attachments. Data
EOF remains drainable until detach; neither case cancels the accepted backend
operation.

A transport loss without a WebSocket close frame terminates with
`:channel_io`, rather than implying clean EOF or successful event/migration
completion. All writes, including pong and close frames, use the lesser of the
connection timeout and remaining stream lifetime. Local cleanup still neither
cancels nor replays an accepted backend operation.

Dynamic-console wire comparisons use no project/member: the pinned operation
WebSocket helper omits those parameters. Explicit selection is independently
checked on every Opsmaru request under the approved connection contract, as
with direct backups. Actual cluster forwarding remains a real-backend gate.

Image relay copies use host-owned staging sinks and rewindable enumerable source
factories. A split export requires both rootfs sink and source, including an
empty rootfs part. A missing, invalid or failed rootfs source returns
`:missing_relay_adapter` before the target upload; it never substitutes a
metadata-only image. Staging remains host-owned and is not deleted on failure.

## Changing certificates

A host can replace the client certificate, key and CA files at any time. Every
new HTTPS connection reads them again, so the change applies to the next
connection of every kind: buffered requests, transfers, raw channels, WebSockets
and gateway relays. File modification times do not matter. A changed
`fingerprint` applies to the calls made with the changed connection. TLS sessions
are not resumed, so the server's certificate is checked for each connection.

**Connections that are already open keep the identity and trust they were opened
with.** This includes consoles, event streams, SFTP sessions, running transfers
and gateway exchanges. If the old certificate or CA must stop being used at once,
close them. Idle pooled sockets opened with the old files are not used again.

Replace each file in one step: write the new file beside the old one, then rename
it. Between replacing the certificate and replacing the key, the two do not match.
Calls made in that moment fail before a connection is opened, with the same error
as for a server that cannot be reached: `:connection` for requests and transfers,
`:upgrade_failed` for raw channels, `:websocket_upgrade` for WebSockets. Nothing
was sent, so the host can call again. The same happens when a file is missing or
incomplete. The library itself never retries.

The certificate file holds the client certificate first, then any intermediates.
The key file holds exactly one private key, without a password. Each file may be
at most 1 MiB, with at most 256 certificates.

## Optional HTTPS connection pool

Add `{:nimble_pool, "~> 1.1", runtime: false}` to the host's dependencies and
start the pool in the host supervision tree.

```elixir
{Opsmaru.Incus.ConnectionPool, name: MyHost.IncusPool,
 max_bindings: 64, size: 4, idle_timeout: 15_000, max_connection_age: 60_000}
```

Pass `pool: MyHost.IncusPool` to `Connection.https!/2` alongside the host's
existing owner and TLS options. Each authorized buffered GET or HEAD can
reuse a verified socket for the same owner, origin, credentials, trust and
authentication requirement. Project and cluster-member selection still
apply to each request. Credential rotation selects a new binding.

The defaults above cap retained bindings, sockets per binding, idle time,
and connection age. Acquisition has a five-millisecond budget capped by the
request deadline. When no slot is available, the request can open a fresh
connection. Idle and age checks run on checkout and periodically. Idle
binding reclamation runs on the idle interval, plus a bounded sweep across
the configured bindings. Host shutdown closes idle sockets and lets
requests already using a socket finish within their original deadlines.

This slice pools only verified HTTPS buffered reads. Mutations, Unix
requests, gateway relays, streams and upgrades use fresh connections.

## Coverage limitations

`Opsmaru.Incus.Preseed.apply(client, native_config, timeout: 30_000)` explicitly
applies native server, pools, default-project networks, projects, other networks,
volumes, profiles, certificates, cluster configuration and cluster groups in
the pinned helper's order. It preserves ETags, config/device merges, project
defaults and group nil-versus-empty membership semantics. Calls are bounded to
128 records and one total deadline. JSON input uses native typed defaults and
config coercion; ambiguous field-case aliases are rejected before I/O.

The success result's `changes` contains native successful mutation responses.
On failure, `error.response.completed` retains that bounded result and
`error.response.failure` retains the latest native failure or accepted response;
the native error code, HTTP status and operation URL remain available. A result
budget failure can occur after acceptance and retains that response for host
reconciliation. No rollback, mutation replay, trust generation or startup hook
is provided. Like the pinned helper, a network/profile/volume/group read error
leads to one create attempt; a create failure stops the call. Cluster completion
uses bounded native polling, separately from the compared configuration wire
sequence. YAML and actual server/cluster acceptance remain separate.

`NetworkModels.normalise/1` explicitly applies the eight pinned network
normalizers to a supported `Model`: ACL rules, address sets, forward ports/puts/
posts, and load-balancer backends/ports/puts. It uses typed JSON defaults and
native omission rules, trims exactly Go's Unicode whitespace, and canonicalizes
IP addresses only where the upstream helper does. Input/output are bounded to
1 MiB. This explicit typed projection discards unknown fields; ordinary
`Model.decode/2` remains lossless and mutations do not normalize implicitly.

`HTTP.client/1` provides a portable immutable handle for the native HTTP helper
slice without starting a pool or process. `HTTP.request/4` takes a supported
HTTP verb, relative native API path, and binary `body`/validated `headers` options.
It returns a raw `HTTP.Response` containing status, ordered duplicate headers,
separate trailers, binary body and originating connection/identity. `header/2`
uses the first value like Go Header.Get. Request/response capture uses the
connection's finite byte limits and request deadline; larger native transfers
use the streaming APIs above. HTTP response receipt does not establish native
operation completion. 3xx/305 responses are returned without redirect or replay.
The official differential uses an explicitly non-replayable request, matching
the foundation's mandatory no-mutation-replay contract. Arbitrary URL clients,
mutable shared pools and OIDC adapters are not provided by this native slice.

`WebSocket.open(client, path, headers: [{"x-custom", "host-value"}])` provides
the direct native DoWebsocket slice over the same bound Unix/verified HTTPS
transport. Header names/values/counts are bounded and protocol/authentication
headers remain transport-owned. `WebSocket.upgrade_response(channel)` returns
the native 101 status, ordered headers and originating connection/identity
while the local channel is alive. Its body is nil; coalesced bytes belong to
the queued WebSocket frames. Existing owner/lifetime/frame/queue bounds and
close/error/EOF semantics apply. This does not expose an arbitrary dialer or
an OIDC adapter.

The checked manifest currently has 307 JSON descriptors (268 named-Go methods and 39 REST-specific descriptors: 25 PATCH methods, four storage reads, recorded exec output list and delete, debug repair, four bucket backup calls, two collection volume creates and `GetAPIVersions`), 1239 partial
reference mappings and 41 missing declarations out of 1,280. Native Incus
method evidence is scoped to that implementation; OCI and SimpleStreams each
have 20 partial concrete method mappings and none missing; full protocol/option
coverage is still partial. Interface entries
and schemas account for some mappings; these counts are not distinct client
operations. Schema-derived field validation and positive fixture results do
not establish full Incus semantic behavior. `scripts/update-incus-coverage.py`
regenerates mappings and checks evidence paths, never relabeling partial as full.

Local instance/snapshot/volume copy and move requests, and remote HTTPS pull/push
copy preparation, are compared with official helpers. Copy request bodies now
compare complete objects, including native zero/omitted fields, rather than
checking only supplied fields. The default/empty-name and active/inactive option
matrix compares all 32 instance, two snapshot and eight volume boolean combinations
in pull/push modes, locally and across separate HTTPS fixtures. Same-origin cluster
tests cover colocated and different members, internal-copy extensions, absent
targets, source-server fallback and different projects. These are fixture
comparisons, not a deployed cluster acceptance claim. Instance copy retains every writable DTO
field, including restore/disk-only. An omitted/empty volume destination name
remains empty as in the pinned helper; instance/snapshot defaults retain their
native source/parent name. Bidirectional binary/text relay across control/data
channels, EOF, silent deadlines and native upgrade rejections are independently
verified. Peer-observable fixtures also verify every opened socket closes after
a later channel upgrade fails and after relay caller loss, with accepted handles
retained and no mutation replay or cancellation. Copy option preflight includes the pinned target-side check for
`instance_allow_inconsistent_copy`; its misleading upstream error text says
source, but the actual `CopyInstance` receiver checks the target. Dependent
instance migration devices use the native capitalized `Devices` key. Internal
volume copy source location falls back to the discovered server name; local
snapshot copies send the native empty type rather than the remote parent type.
The current [task 3.9 behavioral checklist](https://github.com/upmaru/opsmaru-incus/blob/main/docs/task-3-9-closure.md#current-behavioral-checklist--audited-2026-10-15)
separates implemented bounded contracts from missing endpoint methods, evidence,
approved restrictions and separate acceptance gates. The Go declaration counts
are not endpoint completion counts. The checklist audits 247 documented verb/path
pairs plus 46 query/access variants; all 247 pairs are in the checked
evidence manifest and complete under reviewed completion records:
native wait, events, exec, all eight B01 mutations, conditional instance
PATCH, all twenty B02 inspection rows, 51 B09 network rows, all forty B10
administrative rows, all 24 B05 PATCH rows, 28 stream-free B08 storage rows and
all nineteen stream-free B11 instance and image rows, all three B07 recorded exec
output rows, the B12 debug repair row, the eight S07 auxiliary byte stream
rows, the eight S04 file transfer rows, the nineteen S06 backup and archive
rows, the six S10 copy and migration rows, the three S05 image transfer
rows, the two S02 console rows (console attachment and the operation
WebSocket), the two S08 NBD rows and the two S09 SFTP rows. S11 (OCI) and
S12 (SimpleStreams) are certified under rowless records that name their pinned
declarations, so every stream contract is certified. Task 3.9 and
`complete_port` stay incomplete until the closing review. No
full-port or new backend/hardware acceptance follows from those fixtures.

The callback listener has at most `min(queue_limit, 128)` handlers and one callback
worker at a time. Each worker is limited by the connection timeout and remaining
stream lifetime; workers die with their listener. A callback exception or timeout
terminates that local subscription with a redacted error. Native event data is
passed explicitly as a `Model`, not logged. Listener, send and subscription
fixtures run over Unix and verified mutual HTTPS with peer-closure checks. When
the connection's request context ends a listener, `wait/2` returns that
context's `:canceled` or `:deadline`.
Operation/remote-operation handler orchestration remains unimplemented.

Typed metadata extraction uses a 1 MiB projection budget. Generic native Go
`any` values have float64 numeric semantics; use the original response/model
when exact received JSON integers or unknown fields matter. Token helpers retain
native address strings as data; they do not approve or follow those addresses.
Remaining model/YAML/helper parity is still incomplete.

The pinned `shared/ws/proxy.go` closes both peers when either forwarder finishes;
it does not reconnect automatically. Opsmaru follows this local channel lifetime
and keeps native operation identities available for host reconciliation. Neither
stream EOF nor successful forwarding proves backend copy/migration completion.

Direct backup POST and instance and bucket export comparisons also run with no
selected member: those pinned Go helpers append project but omit target. Opsmaru retains the explicit member parameter
under the approved connection contract, checked independently by a wire fixture.
Actual backend forwarding remains a real-Incus acceptance item.

`Model.etag_values/1` returns the native inputs, including bucket key secrets;
these are privileged raw values, not a replacement for the server ETag header.
Writable projections preserve present nulls/absence; native Go zero-value JSON
materialization and remaining custom JSON/YAML helpers are still partial.

## Known pinned oracle limitations

The pinned event-based `operation.WaitContext` calls `Cancel()` when its local
context expires (`client/operations.go`). The approved operation contract requires
local timeout/disconnection to retain remote work. Opsmaru's bounded polling wait
does not issue a DELETE; its operation fixtures independently verify this required
behavior. Future context/event wait helpers must retain that boundary rather than
copying the oracle's cancellation side effect.

At Incus v7.0.1 SHA `13f3992766142d5087fff2e362cd2e1a75294fe8`,
`rawConn` uses `http.ReadResponse(bufio.NewReader(conn), req)` and returns the
underlying socket, discarding prefetched protocol bytes. Official SFTP/NBD
fixtures pass when headers/data arrive separately but lose coalesced `00 ff 80`.
Opsmaru preserves these bytes as required by the approved native-stream spec;
independent raw and verified HTTPS fixtures prove that behavior. The unchanged
oracle defect is recorded, not treated as correct behavior or an approval gate.

The official console helper with nil I/O accepts its POST before returning
`A terminal must be set`; the method fixture compares the POST and separately
checks this error. Actual channel and control behavior is compared with the
pinned helpers in `console_contract_test.exs`. Private-image positive comparisons use native hexadecimal
secrets; the pinned Go private-image helper double-escapes special-character
secrets. No upstream patch or real workload is used by these fixtures.


SimpleStreams (stream contract S12) is **certified** by
`s12_simplestreams_image_server_v1` (2026-11-02), matching the pinned
`ProtocolSimpleStreams` client over explicit verified HTTPS. It is constructed
without contacting a backend:

```elixir
stream = Opsmaru.Incus.SimpleStreams.new!(https_connection, context,
  architecture: "aarch64", certificate: server_pem)
{:ok, catalog} = Opsmaru.Incus.SimpleStreams.refresh(stream)
{:ok, image} = Opsmaru.Incus.SimpleStreams.alias(catalog, "ubuntu/24.04/arm64", "container")
{:ok, result} = Opsmaru.Incus.SimpleStreams.image_file(catalog, image.data["target"],
  %{metadata: metadata_sink, rootfs: rootfs_sink})
```

Supply a connection without project/member or Incus-authenticated-header selection.
The host supplies architecture explicitly; pin-equivalent platform selection uses
the oracle's native architecture (including its Darwin x86_64 fallback). Catalog
requests share one deadline and aggregate response byte limit; `queue_limit`
bounds image/alias expansion. Sinks acknowledge binary chunks with `:ok`. As
natively, each part is checked against its SHA-256 only (`"Hash mismatch for <url>: ..."`), and the delivered metadata then rootfs bytes must hash to the
image fingerprint ("Image fingerprint doesn't match. Got ... expected ...").
Requesting only one part of a split image therefore fails, as in Go. A failure
can leave partial host output, which the host must discard or reconcile.
Catalog and download failures carry Go's text, such as "Failed parsing stream:
Unable to fetch <url>: 404 Not Found". There is no automatic retry, HTTP
downgrade, redirect following, `/dev/incus/sock` discovery or file creation.
Without an optional host delta adapter and source, downloads use full files.
Conversion failure never falls back or replays delivered bytes.

`certificate:` is Go's `TLSServerCert`: one public PEM that connection info
reports and copies send as the source certificate (empty by default). An
optional `cache_adapter:` with `cache_config:` (and `cache_expiry:`, one hour by
default) implements `SimpleStreams.CacheAdapter` in place of Go's cache
directory, with the same namespace, expiry, stale fallback and 404 invalidation;
shared code writes no files. Approved differences: `refresh/1` is explicit
where Go loads lazily, one deterministic delta is converted, a catalog JSON
decoding error's detail is the Elixir decoder's, a connection, TLS or timeout
failure is the library's error kind rather than Go `net/http` text, and the
local architecture is host-supplied. These fixture results do not establish installed converter or
cache, public server or real-backend acceptance.


Image-based create/rebuild retains the source connection's project. An explicitly
conflicting `source.project` fails before source token creation or target POST.
The unchanged v7.0.1 helper does not infer this field; oracle comparisons use its
explicit request field while an independent test records that reference omission.
Opsmaru preserves the host-selected project rather than silently choosing another
project's alias. Complete typed request projections include native default fields.

CA trust files are read within authorized TLS setup with a 1 MiB/256-certificate
bound and passed to OTP as DER roots. No host trust filename is registered for
periodic shared-cache refresh; removing a file fails subsequent use locally rather
than crashing other TLS connections. Construction stays passive, and peer identity,
validity, configured pin and client certificate/private-key authentication checks
remain enabled.


Optional delta conversion is explicitly supplied by the host:

```elixir
stream = Opsmaru.Incus.SimpleStreams.new!(https_connection, context,
  architecture: "aarch64",
  delta_adapter: MyHost.DeltaConverter,
  delta_config: private_converter_ref)
{:ok, catalog} = Opsmaru.Incus.SimpleStreams.refresh(stream)
{:ok, files} = Opsmaru.Incus.SimpleStreams.image_file(catalog, fingerprint,
  %{metadata: metadata_sink, rootfs: rootfs_sink},
  delta_source: fn base_fingerprint -> MyHost.base_ref(base_fingerprint) end)
```

`delta_source:` is Go's `DeltaSourceRetriever`: it receives the source
fingerprint of each `root.delta-<fingerprint>` file and returns an opaque base
source or `nil`. The first match by source fingerprint is converted.

`MyHost.DeltaConverter` implements `SimpleStreams.DeltaAdapter`. Its `convert/3`
receives a unique `call_id`, absolute `deadline`, verified connection/context,
opaque host base source (as `base.source`) and native delta/rootfs manifests. Call
`request.download_delta.(delta_sink)` synchronously once to receive checksum-
verified delta bytes, then emit converted rootfs chunks through the acknowledged
emitter. As natively, converted output is checked by the combined image
fingerprint, not against the full rootfs manifest. Repeated/reentrant
or foreign calls and failed acknowledgements reject further output. Delta plus
converted-output bytes share the remaining aggregate stream budget. Resources
are host-owned; `cleanup/3` receives the call identity and completion/failure/
deadline/owner-loss outcome under a bounded cleanup budget. No xdelta command,
conversion files or base-image lookup is supplied by Opsmaru. Installed actual
conversion, process/file cleanup and platform acceptance remain unverified.


Sink raises/throws/exits are caught by the delta emitter and latch rejection,
including when a converter catches failures itself. Adapter callbacks share a
per-call scope with nested library transport workers; no worker begins callback
work before registration. Cleanup waits for those workers to terminate, including
nested delta sinks, rather than racing their kill signals. The scope bounds tracked
workers by `connection.queue_limit`. If host callback termination is delayed beyond
the caller's deadline plus cleanup allowance, the caller receives a privileged
`adapter_cleanup` result with `call_id` and `cleanup_pending: true`; the independent
controller retains the scope and defers cleanup until work actually stops. Such a
result is not successful cleanup or installed-adapter acceptance.


Remaining origin conveniences now include `SimpleStreams.http_client/1`,
`http_request/4` and `disconnect/1`, plus `OCI.disconnect/1` and
`alias_architectures/4`. SimpleStreams HTTP accepts relative origin paths and
preserves the explicit query without adding project/member parameters; its
raw response retains binary bytes, status, duplicate headers, ETags and binding.
Absolute URLs, traversal, malformed/control queries and fragments reject before
I/O. Requests retain existing deadlines/byte limits, do not follow redirects
and never replay mutations. Disconnect is the pinned no-op: immutable catalogs
and host conversion work are unaffected, and no pool is owned by these values.

OCI alias architecture keys use the host-supplied local architecture, which
can differ from the inspected image architecture. The result returns a new
immutable cache and native alias models; invalid local configuration and the
pinned VM-type rejection occur before adapter work. No platform CLI is invoked.
OCI and SimpleStreams connection info and HTTP are compared with the pinned
client under S11 and S12.


Image pull/push failures preserve an inner `:uncertain` as the top-level kind;
malformed accepted push-token metadata is uncertain and never triggers export.
Privileged error state retains `source` or `target` acceptance and the original
`error`, including its raw response, binding and any later native operation URL.
The primary URL prefers the inner operation when known, otherwise the earlier
accepted handle. Reconcile each handle on its originating client; a lost response
may leave another accepted operation unknown. No token, copy or export is replayed.


`Constants.names/0` and `fetch/1` expose all 188 pinned API constants by native
string name, including exact status/response/instance/lifecycle values. They are
pure model data: returning an authentication or feature enum does not implement
or activate that feature. The generated native oracle and checked data can be
reproduced with `python3 scripts/check-incus-constants.py --write`, or verified
without edits by omitting `--write`.

`SimpleStreams.connection_info/1` returns the canonical explicit HTTPS origin
and native protocol/default fields without a request or credential-file read.
Its certificate is the explicit `certificate:` PEM, empty by default: a
CA/fingerprint reference is never read as a server PEM, and the native
CA-configured getter has the same result. TLS verification
still uses the connection's explicit trust and client-key references when needed.

`RequestContext.new!(timeout: milliseconds)` creates an explicit local lifetime
with a finite absolute deadline and owner PID (optionally supplied with `owner:`).
It starts no worker or socket. `cancel/1` is idempotent; the first terminal reason
remains observable with `status/1`. Bind it immutably with
`Incus.with_context(client, request_context)`, `Connection.with_context/2`, or
`Incus.connect(connection, host_context, request_context: request_context)`.
Host identity/readiness and connection credentials remain independently bound.

Unlike the pinned Go helper's shared receiver mutation, binding returns a new
Elixir value: the original client and other connections retain their contexts.
Cancellation before dispatch returns canceled with no I/O; interrupted dispatched
mutations remain uncertain. Absolute deadlines and owner loss stop blocked
requests, acknowledged sinks and owned raw/WebSocket/listener/console resources.
Context checks occur at entry and independent guards observe cancellation within
20 ms when scheduled. Local closure never sends backend DELETE or replays work.

`Operation.get/1` reads the retained snapshot; `refresh/1` fetches a new native
snapshot and preserves errors/ETags/identity. `wait_with_context/3` limits local
waiting, including long poll sleeps, and retains the last native snapshot after
cancellation. The original handle remains available for reconciliation. This
implements the approved no-backend-cancellation exception to native WaitContext.

`GetOperationUUIDs` follows the daemon: without recursion the daemon groups
operation URLs by status, which the pinned Go method cannot decode. The client
flattens that map (and still accepts a flat list), so the call works against a
real daemon; this is a recorded approved difference.

`GetAPIVersions` (`Incus.call/4`, no arguments) reads the unversioned root
`GET /` and returns the server's supported API version paths, for example
`["/1.0"]`. The pinned Go client has no such method; the request is sent exactly
as `GET /` with no project or target, and non-string entries are rejected.

Administrative writes (server, certificate, cluster, cluster group and member,
profile, project and warning) are `Incus.call/4` methods. `UpdateCluster`,
`CreateClusterMember`, `UpdateClusterMemberState`, `RenameProject` and
`CreateCertificateToken` return an accepted operation, observed through native
`/wait`; the others are synchronous. Guarded fields are refused before dispatch
as in the pinned client: cluster join fields need `clustering_join`, a member
`failure_domain` needs `clustering_failure_domains`, and `CreateCertificateToken`
requires `token: true`. A client the server does not yet trust bootstraps trust
with `CreateCertificate` and a `trust_token` body; discovery reports
`auth: "untrusted"` and the request is sent unchanged.

The typed native long-poll methods `GetOperationWait` and `GetOperationWaitSecret`
(`Incus.call/4`) are separate from polling. `timeout` must be an integer in
0..3600; the native indefinite `-1` is rejected. `GetOperationWaitSecret`
requires a nonempty lowercase hexadecimal secret (as daemon operations issue)
up to 1024 bytes; empty or arbitrary secrets are rejected before I/O rather than
sent as a plain wait. A finite wait that returns a running snapshot is not
completion, and a local deadline or cancellation never cancels the operation.

Host OCI/delta calls inherit the context deadline and run per-call cleanup after
tracked workers stop on local cancellation. Cleanup receives canceled as its
outcome; delayed termination retains the existing visible cleanup-pending gate.
Installed adapters must still enforce their separate external-resource contract.
`Incus.disconnect/1` is passive: immutable clients own no pool; close separately
owned channels/listeners or cancel their explicit request context when desired.
These slices do not complete remaining handlers, SFTP, copy/protocol matrices
or all model/JSON/YAML helpers in task 3.9.


`Response.decode_native(type, json)` explicitly projects `"Response"`,
`"ResponseRaw"` or `"ResponseType"` JSON into a native `Model`. It materializes
native zero defaults, drops unknown fields and accepts arbitrary response-type
strings; the wire envelope decoder retains its stricter sync/async/error
contract. `Model.decode/2` continues retaining absent/null/unknown fields.
Response metadata preserves parsed JSON integer precision; ResponseRaw metadata
uses native float64 values. Comparison is of parsed RawMessage data and exact
float64 bits, with no guarantee of Go's raw JSON number/whitespace spelling.

Input and projected output are limited to 1 MiB and nesting to 64 levels.
Duplicate object keys, ambiguous case aliases and non-ASCII envelope keys
reject. ResponseRaw also rejects negative zero with an integer mantissa,
including exponent forms, whose sign the JSON parser discards; decimal signed
zero is preserved. Failures return a redacted `:invalid_response_model` error.
This pure helper performs no I/O, does not create an accepted operation and
does not establish YAML or complete Response type parity.


The native names `GetInstanceFileSFTP` (`%{"name" => instance}`) and
`GetStoragePoolVolumeFileSFTP` (`%{"pool" => pool, "type" => type, "name" => name}`)
also dispatch through `Incus.call/4` with no options. They return `SFTP` sessions,
distinct from the raw connections returned by `sftp/2` and `volume_sftp/4`.
Sessions and `SFTP.File` values redact native bytes on inspection; a file's
native handle stays inside its session.

```elixir
{:ok, sftp} = Incus.file_sftp(client, "instance")
:ok = SFTP.mkdir_all(sftp, "srv/app")
{:ok, entries} = SFTP.read_dir(sftp, "srv")
{:ok, stat} = SFTP.stat(sftp, "srv/app")
{:ok, matches} = SFTP.glob(sftp, "srv/*.conf")
{:ok, file} = SFTP.create(sftp, "srv/app/config")
{:ok, _bytes_read} = SFTP.File.read_from(file, File.stream!("config", 65_536))
{:ok, _offset} = SFTP.File.seek(file, 0, :start)
{:ok, _written} = SFTP.File.write_to(file, fn chunk -> IO.binwrite(device, chunk) end)
:ok = SFTP.File.close(file)
:ok = SFTP.close(sftp)
```

Typed SFTP (stream contract S09) is **certified** by `s09_typed_sftp_v1`
(2026-10-30), completing instance SFTP (`GET /1.0/instances/{name}/sftp`) and
custom volume SFTP (`GET /1.0/storage-pools/{pool}/volumes/{type}/{name}/sftp`)
on Unix and mutual HTTPS together with S08. It matches the pinned `pkg/sftp`
v1.13.10 client the Incus helpers return: 128 KiB packets and the package
defaults otherwise.

- A session is shared, as goroutines share a Go `*sftp.Client`: any process may
  call it, and requests are pipelined with distinct ids whose replies are
  matched by id. It closes on `close/1`, peer EOF, its stream lifetime, or when
  the process that opened it exits. In-flight requests are bounded by the
  connection's `queue_limit`.
- `stat/2`, `lstat/2`, `read_dir/2`, `read_link/2`, `real_path/2`, `getwd/1`,
  `link/3` (`hardlink@openssh.com`), `symlink/3` (OpenSSH argument order),
  `chmod/3`, `chown/4`, `chtimes/4`, `truncate/3`, `set_extended_data/3`,
  `stat_vfs/2` (`statvfs@openssh.com`), `remove/2`, `remove_directory/2`,
  `rename/3`, `posix_rename/3` (`posix-rename@openssh.com`), `mkdir/2`,
  `mkdir_all/2`, `remove_all/2` and `has_extension/2` send the pinned packets,
  including the compound steps of `remove/2`, `mkdir_all/2` and
  `remove_all/2`.
- `glob/2` and `walk/3` (the kr/fs `Walker` order, with a `skip:` function for
  `SkipDir`) follow the pinned client, and `join/1`, `split/1` and `match/2`
  are Go's `path.Join`, `path.Split` and `path.Match`.
- `SFTP.Stat` carries Go's `FileInfo` name (the base of the requested path),
  signed size and `FileMode` (`file_mode`, with `Stat.dir?/1`), plus the native
  mode, times, owner, group and extended pairs. `SFTP.StatVFS` carries the
  extension's eleven fields.
- Paths are sent as given, as the pinned client does; only packet and
  connection bounds apply. Each outgoing packet must fit `max_request_bytes`
  and `max_chunk_bytes`; replies are limited to 132096 bytes and
  `max_response_bytes`.
- Native status errors are `:sftp_status` with the code, message and language,
  plus `response.class` (`:eof`, `:not_exist`, `:permission` or `nil`) as Go
  normalizes them and `response.op`/`response.path` where Go returns an
  `os.PathError`. `mkdir_all/2` on a file returns `:not_directory`, and
  `glob/2` with a malformed pattern `:bad_pattern`.
- A request whose local deadline passes fails alone; the session continues. A
  possibly dispatched mutation is `:uncertain` with its native request id and
  is never replayed, and its late reply is discarded. A compound call stops at
  the first error that is not a native status rather than sending further
  mutations. A reply that does not decode fails its own request (mutations as
  `:uncertain`); malformed, oversized or unmatched frames end the session and
  fail every pending request.

Files mirror the pinned `*sftp.File`:

- `open/2`, `create/2` and `open_file/3` send Go's OPEN. The flags
  `:read_only`, `:write_only`, `:read_write`, `:append`, `:create`,
  `:truncate` and `:exclusive` map like Go's `toPflags`: no access flag means
  read-only, and conflicting access flags send neither read nor write.
- Any process may use a file. Go's per-file lock is kept: cursor calls
  (`read/2`, `write/2`, `seek/3`, `write_to/2`, `read_from/2`, `sync/1`,
  `close/1`) take turns, positional and attribute calls (`read_at/3`,
  `write_at/3`, `stat/1`, `chmod/2`, `chown/3`, `truncate/2`,
  `set_extended_data/2`) overlap each other but not a cursor call, and a waiting
  cursor call holds back later calls. A process that exits while holding or
  waiting for the lock releases it.
- Reads up to 128 KiB are one request, continued after short replies. Larger
  reads are pipelined in 128 KiB chunks in offset order with up to 64 requests
  per file plus one dispatched ahead, within the connection's `queue_limit`; a
  short chunk means end of file. Reads that reach the end return
  `{:eof, data}`.
- Writes and `read_from/2` send one 128 KiB WRITE at a time, as the helpers
  leave Go's concurrent writes off. `read_from_with_concurrency/3` is Go's
  explicit pipelined upload. A full 128 KiB WRITE frame is 131,097 bytes plus
  the handle, so `max_chunk_bytes` and `max_request_bytes` must allow it
  (132,096 does); smaller bounds reject it before I/O.
- `write_to/2` sends Go's STAT of the opened path, then streams the file into an
  acknowledged sink: regular files over 128 KiB with Go's read-ahead, others one
  request at a time. As natively, a pipelined copy leaves the position at the
  read that found the end. `read_from/2` takes an enumerable of binary chunks.
- `sync/1` sends `fsync@openssh.com` only when the server announced it with
  data `"1"`; otherwise it fails locally with status 8, as Go does.
- Failures keep the byte count Go returns in `response.count`, and for reads
  the bytes received in `response.data`. A WRITE, CLOSE, FSETSTAT or FSYNC whose
  outcome is unknown is `:uncertain`; transfers stop at the first failure and
  never resend a chunk. After `close/1`, every call fails with `:file_closed`
  without I/O.

`test/sftp_operations_reference_test.exs` runs the unchanged pinned client
against an unchanged `pkg/sftp` server fixture rooted in a temporary directory,
on Unix and mutual HTTPS, for instance and volume sessions, with one script of
path and metadata calls and one of file calls. Our client then runs the same
script against the recorded replies, where every request packet (ids
normalized) and result must agree, and again live against a fresh copy of the
tree. Go's pipelined `WriteTo` keeps reading ahead until it handles the end of
the file, so the replay allows only extra reads past an end already seen on
the same handle, and lists them. `test/sftp_session_test.exs` covers
concurrent out-of-order replies, opener and caller exit, request deadlines,
frame failures, the in-flight bound, the file lock, the pipelining window,
uncertain writes, upload and sink failures and FSYNC.

Approved differences: `read_from/2` reports a failed final short write, which
Go's `ReadFrom` ignores, and sessions end with their stream lifetime, which
also bounds lock waits. Approved exclusions: cluster forwarding, real-daemon
SFTP acceptance and Go client options the Incus helpers never set.

## Live noninteractive exec output

`Session.exec/3` opens the accepted channels in the pinned `ExecInstance`
order: `control` first, then 0, 1 and 2. Incus starts the command once the
stdio channels connect, so opening `control` last let a quick command end the
operation first and the control connection fail with `Only running operations
can be connected`.

`Session.collect/4` consumes a creator-owned `Session.exec/3` session with
`wait-for-websocket=true`, no interactive terminal and no recorded output.
The caller supplies both stdout/stderr binary sinks returning `:ok`;
collection sends the native stdin write barrier. Finite binary stdin goes in
the `:stdin` option (at most `max_stream_bytes`), which writes it in chunks
while both outputs drain, as `Session.run/7` does. Input sent with
`Session.input/2` before collecting is written before any output is read, so a
command that echoes its input can fill the output frame queues first.

```elixir
{:ok, session} = Session.exec(client, instance, %{
  "command" => argv, "wait-for-websocket" => true, "interactive" => false
})
{:ok, result} = Session.collect(session, stdout_sink, stderr_sink,
  stdin: stdin_bytes, timeout: 10_000, max_output_bytes: 1_048_576)
# result.operation, result.exit_status, result.stdout_bytes, result.stderr_bytes
```

Collection pulls both channels concurrently with one outstanding read each and
serial acknowledged sinks. Output payload bytes share one limit (default
`max_stream_bytes`); each received frame must also fit `max_chunk_bytes`.
Excess output fails rather than truncating or buffering. Sinks run in a bounded
worker, so they must explicitly send results to their host rather than depend on
the creator's process dictionary. Do not assume ordering between stdout/stderr.

The collection timeout defaults to `stream_timeout` and cannot exceed it. One
absolute deadline includes callbacks and the authoritative operation wait;
existing channel lifetime, request/idle-read timeout, frame and queue limits
still apply. The timeout starts at collection, not command submission or stdin
delivery. Use an explicit host request context to bound that entire sequence.
Output EOF/empty text barriers precede final operation polling; success includes
the native exit status (including nonzero exits). Other text frames reject.

Every started collection closes its local channels, including on limits,
sink rejection/exception, deadline, cancellation or owner loss, without Incus
cancellation or replay. Errors retain accepted operation identity and bound
response data for reconciliation; delivered sink side effects remain host-owned.
Invalid options, foreign creators and unsupported sessions reject before channel
IO and leave the session to its creator. Recorded-file output, interactive IO,
full Go argument orchestration and tool policy remain outside this subset.

`Session.run/7` combines submission, negotiation, finite binary stdin and the same
acknowledged output sinks. It drains both outputs while writing stdin in chunks
of at most `min(max_chunk_bytes, max_response_bytes)`, with one outstanding write
and one read per output.
Its absolute lifetime starts before POST and includes callbacks and final wait:

```elixir
{:ok, result} = Session.run(client, instance, %{
  "command" => argv, "wait-for-websocket" => true, "interactive" => false
}, stdin_bytes, stdout_sink, stderr_sink,
  timeout: 10_000, max_input_bytes: 65_536, max_output_bytes: 1_048_576)
```

All three options default to the corresponding connection stream limits and may
only lower them. Unsupported mode, invalid options/sinks or excess stdin reject
before POST; native command/environment fields retain typed request-byte bounds.
Input closure must acknowledge before final polling. A shorter host context and
host cancellation still apply; the private lifetime never cancels that context.
Returned operation/response bindings use the original client for reconciliation.
Loss of a possibly accepted POST response is uncertain; known accepted identity
survives negotiation/callback failures. Local channels/workers close without
DELETE or replay. Tool argument policy, captured/truncated results and arbitrary
input producers remain outside this subset; interactive and recorded-output
sessions are submitted through `Session.exec/3` as described below.

### Completed exec submission contract

`POST /1.0/instances/{name}/exec` and stream contract S01 are complete under the
reviewed record `b03_exec_v1`. Over Unix and verified mutual HTTPS, the unchanged
`ExecInstance` is compared for collected noninteractive `Session.run/7`,
`wait-for-websocket=false` through `Incus.call/4`, an interactive PTY through
`Session.exec/3` (channel 0 plus control), `record-output=true` submission,
empty output with exit 0 and nonzero `user`/`group`/terminal size with a
nonempty `cwd`. `record-output` requires `container_exec_recording`, and any
`user`, `group` or `cwd` requires `container_exec_user_group_cwd`; both reject
before dispatch, as natively.

Interactive and non-collected sessions expose host-owned channels rather than
the pinned client's reader/writer mirroring. `Session.resize/3` and
`Session.signal/2` write the native `window-resize` and `signal` control
messages; width and height must be in 1..65535 and signals in 1..64, otherwise
the call raises `FunctionClauseError` before any frame is written. Each channel
upgrade sends its operation secret plus the host `project`/`target` routing; the
pinned client sends only the secret and the pinned daemon ignores routing on
this route; this routing is an approved, maintained difference. Native
400/403/404 are returned without acceptance; upgrade rejection is
`:stream_negotiation` and unsupported fds metadata is `:invalid_stream_metadata`,
both retaining the accepted operation and closing opened channels. A request
context that ends while an upgrade is pending reports its `:deadline` or
`:canceled` (also from `WebSocket.open/3`), again with the accepted operation. `exit_status/1` reports `:operation_pending` until completion,
and absent channels are `:missing_channel`.

`record-output` is submitted only: recorded-output listing, download and
deletion remain B07 and unimplemented. Cluster forwarding, arbitrary producers
and tool capture/truncation policy are excluded. Real-daemon exec/PTY and Macus
acceptance are separately recorded.


Conditional partial instance updates use `Incus.call(client, "PatchInstance",
%{"name" => "guest"}, body: %{"description" => ""}, etag: prior_response.etag)`.
Supply the exact nonempty ETag from the prior read (maximum 1024 bytes). Field
omission/null/false/empty values are preserved, Incus owns merging, and success
is an empty synchronous response rather than an operation. Dispatched failures
remain uncertain without replay. The endpoint is partial: unconditional PATCH,
full field/cluster behavior and real-daemon merge acceptance remain unverified.


The initial-tool inspection profile now fixture-verifies ten existing list/get
methods across projects, profiles, networks, storage pools and custom-volume
samples. See `fixture_contracts.initial_inspection_v1` in the endpoint manifest
for required cases and scope. These ten selected whole endpoints remain partial;
only these ten method contracts have this explicit profile. Catalogue queries,
Unix/mutual HTTPS, DTO results, 403/404/type rejection, declared extension checks,
byte bounds and deadline/cancellation peer cleanup have evidence. Other selectors,
volume types, fields, tool policy and backend acceptance remain separate.

Conditional project/profile/image/snapshot updates use `PatchProject`,
`PatchProfile`, `PatchImage` and `PatchInstanceSnapshot` through `Incus.call/4`.
Supply `name`, `fingerprint`, or snapshot `name` plus `snapshot` path arguments,
an existing Put-model body map, and an explicit nonempty caller ETag (1..1024 bytes).
All resource path arguments must be nonempty. No local read, merge or default
materialization occurs. Projects require `projects`; snapshot updates require
`snapshot_expiry`. Field absence/null/false/empty are retained where model-valid.

Project/profile/image return HTTP 200 empty sync success. Snapshot PATCH returns
HTTP 202 native asynchronous acceptance; `Operation.from_response/2` creates a
bound handle, and completion needs a separate explicit wait/poll. Image PATCH
fixtures cover auto_update/public/properties; effects of other ImagePut fields
are not inferred. Native errors and uncertain dispatch retain known identity
without replay. The shared five-method Unix/mutual-HTTPS fixtures compare unchanged
Go RawQuery transport and independent endpoint shapes, not named Go PATCH methods
or real-daemon merges.

B05 adds conditional `PatchServer`, `PatchCertificate`, `PatchClusterGroup`,
`PatchClusterMember`, `PatchImageAlias`, `PatchInstanceMetadata` and
`PatchWarning`. Each takes the path arguments, body model, extension and field
guards of its pinned PUT counterpart (`UpdateServer`, `UpdateCertificate` and so
on); a member `failure_domain` still needs `clustering_failure_domains`. All
return HTTP 200 empty sync success. A caller ETag is always required, even though
the daemon does not check If-Match on warning PATCH. The four earlier PATCH
methods and these seven are complete under reviewed `b05_*` records, compared
with Go RawQuery for empty, one-field, every-field, cleared (`false`, empty or
zero), explicit-null and unknown-field bodies. Unconditional PATCH and cluster forwarding are approved
exclusions, and real-daemon merge semantics remain separately recorded.

Network and storage PATCH follow the same rules: `PatchNetwork`,
`PatchNetworkACL`, `PatchNetworkAddressSet`, `PatchNetworkIntegration`,
`PatchNetworkZone`, `PatchNetworkZoneRecord`, `PatchNetworkForward`,
`PatchNetworkLoadBalancer`, `PatchNetworkPeer`, `PatchStoragePool`,
`PatchStoragePoolBucket`, `PatchStoragePoolVolume` and
`PatchStoragePoolVolumeSnapshot`, each with its PUT counterpart's arguments,
body, extension and guards. Volume and volume snapshot PATCH are custom-only (no
volume type argument); the daemon rejects other types on volume PATCH, and other
snapshot types are an approved exclusion. The daemon does not check If-Match on
forward, load balancer, peer or bucket PATCH; the ETag is still required and
sent. Network peer PATCH is a full replace in the daemon, not a merge, so send
every field you want to keep.

Storage reads the pinned client lacks are REST descriptors called through
`Incus.call/4`:

- `GetStoragePoolVolumeTypeNames`, `GetStoragePoolVolumesByType` and
  `GetStoragePoolVolumesByTypeFull` (`pool` and `volType` arguments) list
  the volumes of one type as names, volumes and full volumes.
- `GetStorageVolumeBitmap` (`pool`, `volumeType`, `volumeName` and
  `bitmapName`) reads one bitmap.

The volume type is passed through unchanged. Bucket, bucket key, pool resource,
volume snapshot, bitmap and volume state reads are compared with the pinned
client for every daemon volume type (custom, container, virtual-machine,
image).

Storage writes follow the same contract. The asynchronous ones return an
accepted operation, observed through native `/wait`: volume snapshot create,
rename and delete, and volume rebuild. `CreateStoragePoolBucketKey` returns the
created `StorageBucketKey` model, which the client decodes; a reply it cannot
decode is uncertain. `UpdateStoragePoolVolume` with a `restore` field needs
`storage_api_volume_snapshots`, as in the pinned client. Bitmap create and
delete are synchronous.

The stream-free instance and image calls work the same way:

- image alias create, rename, update, get, list and delete
- image update, refresh and secret
- instance access, log file names, metadata get and update
- console log delete, log file delete and instance bitmap create
- instance rebuild and snapshot update

Image refresh, image secret, instance rebuild and snapshot update return an
accepted operation. `CreateImageSecret` returns the secret in the operation
metadata, which `Inspect` never shows. `UpdateInstances` (`PUT /1.0/instances`)
changes the state of every instance in the connection's project at once, as an
accepted operation. Whether a tool may expose it is a separate policy decision.
The public `?public` alias view is not supported.

Recorded exec output (`container_exec_recording`) is never fetched or deleted
implicitly, unlike the pinned client's `ExecInstance`:

- `GetInstanceExecOutputNames` (`name`) lists an instance's recorded files.
- `Opsmaru.Incus.Streams.instance_exec_output/4` streams one file to an
  acknowledged sink within the connection's response bound.
- `DeleteInstanceExecOutput` (`name`, `filename`) deletes a file only when
  called.
- File names must be one path segment (not empty, `.`, `..` or containing `/`).

The `Opsmaru.Incus.Streams` byte helpers are certified as stream contract S07:

- `metrics/2`
- `network_acl_log/3`
- `instance_logfile/4`
- `instance_console_log/3`
- `instance_debug_memory/4`
- `instance_template_file/4`
- `create_instance_template_file/4`

They are certified together with the `GetInstanceTemplateFiles` and
`DeleteInstanceTemplateFile` calls. Each download delivers raw bytes to an
acknowledged sink within the connection's byte, chunk and deadline bounds.
Cancelling the request context or losing the caller mid-stream closes the
socket and stops the sink. A lost template upload reply is uncertain and never
replayed. The console log helper downloads the text log only; the console
`type` selector (such as the `vga` screenshot) is not supported.

Instance and storage volume files are certified as stream contract S04:

- `Files.read/4` and `Files.volume_read/6` stream a file's bytes to an
  acknowledged sink with its parsed owner, group, mode and type. A directory's
  entries come back as metadata, and a symlink's target as bytes.
- `Files.create/5` and `Files.volume_create/7` upload a file, directory or
  symlink with owner, group, mode and write mode (`overwrite` or `append`).
- `DeleteInstanceFile` and `Files.volume_delete/5` delete one.
- `Files.head/3` and `Files.volume_head/5` send a native `HEAD`. They return
  the same parsed metadata plus the modification time and, for a file, its
  size, with no body. The pinned client has no HEAD method.
- The volume type is passed through unchanged.
- Agent-mode file access (`/1.0/files` inside an instance) is not supported.

Bucket backups the pinned client cannot list, read or rename are REST
descriptors called through `Incus.call/4` with `poolName`, `bucketName` and,
for one backup, `name`:

- `GetStoragePoolBucketBackupNames`
- `GetStoragePoolBucketBackups`
- `GetStoragePoolBucketBackup`
- `RenameStoragePoolBucketBackup`, which returns an accepted operation

They require `storage_bucket_backup`.

Backups and archives are certified as stream contract S06, with the control
plane above and these archive helpers:

- `Files.backup_download/4`, `Files.volume_backup_download/6` and
  `Files.bucket_backup_download/5` stream a backup export to an acknowledged
  sink.
- `Files.backup_stream/4` sends a direct backup POST (`direct_backup`) for an
  instance, volume or bucket and streams the archive to a sink. Its body is the
  typed backup model. A canceled or lost direct backup is uncertain and is
  never resent.
- `Files.backup_import/3` imports an instance backup, with optional `name`,
  `pool`, `config` and `devices` overrides, each behind its native extension.
- `Files.volume_import/4` imports a custom volume backup, or an ISO with
  `type: :iso` and a required `name`.
- `Files.bucket_import/4` imports a bucket backup.
- Imports stream caller chunks and return the accepted operation. A lost
  import reply is uncertain and is never replayed.
- The volume type is passed through unchanged; the pinned volume methods
  address only custom volumes.
- No helper reads or writes a host file; callers own every source and sink.

Copy and migration are certified as stream contract S10, on Unix and mutual
HTTPS:

- `RenameInstance`, `RenameInstanceSnapshot` and `RenameStoragePoolVolume`
  rename; the instance and snapshot renames reject `migration: true` before
  dispatch.
- `MigrateInstance`, `MigrateInstanceSnapshot` and `MigrateStoragePoolVolume`
  require `migration: true`. `MigrateInstance` checks `instance_only`, `pool`,
  `project` and `allow_inconsistent` against their extensions before dispatch,
  and moves an instance to another pool, project or target member. A custom
  volume snapshot (`volume/snapshot`) migrates through its snapshot path only
  with `storage_api_remote_volume_snapshot_copy`.
- `CreateStoragePoolVolume` (synchronous) and
  `CreateStoragePoolVolumeFromMigration` create a volume, including a local
  copy or a pull or push migration target. The pinned client never uses the
  collection route `POST /1.0/storage-pools/{pool}/volumes`; the REST
  descriptors `CreateStoragePoolVolumeInCollection` and
  `CreateStoragePoolVolumeInCollectionFromMigration` (`poolName`) send it with
  the volume type in the body.
- `Copy.instance/4`, `Copy.snapshot/5` and `Copy.volume/6` copy locally or by
  pull, push or relay. Pull and push need the exact host-approved HTTPS origin;
  advertised addresses are never tried. Live instances and stateful snapshots
  also negotiate and relay the `criu` channel.
- `Migration.relay/2` forwards every channel until EOF or its deadline. It
  needs identical source and target channel sets, and a channel that fails to
  open fails the relay and closes the others. The pinned client accepts a
  source superset, skips a failed data channel and starts its relay inside
  `Copy*`.
- `Migration.wait_target/2` and `Migration.cancel_target/1` act on the
  destination operation. In push mode the pinned `RemoteOperation` tracks the
  source's migrate operation instead, and for volume copies it tracks none, so
  its `CancelTarget` cannot cancel. Cancel the source explicitly with
  `Operation.cancel/1` on `migration.source`.
- A lost or malformed source or target reply is uncertain and is never
  replayed. The handle already accepted (the source in pull and relay mode,
  the target in push mode) is kept, and nothing is cancelled.

Image copy is certified with S05, and the operation WebSocket row with S02.

Image binary handoff (stream contract S05) is **certified** by
`s05_image_transfer_v1` (2026-10-28). It completes image creation, upload and
copy target (`POST /1.0/images`), image download
(`GET /1.0/images/{fingerprint}/export`) and push export
(`POST /1.0/images/{fingerprint}/export`) on Unix and mutual HTTPS:

- `CreateImage` JSON bodies for every source kind agree with the pinned client:
  - a private image pull with a secret
  - a public SimpleStreams alias pull
  - a push token request
  - a URL
  - instance and snapshot publish

  A `compression_algorithm` needs `image_compression_algorithm` before dispatch.
- `Images.import/4` uploads send the pinned client's path, headers and bytes:
  - unified uploads, and split uploads with a container `rootfs` or a
    virtual-machine `rootfs.img` part
  - the public, filename, properties, profiles and aliases headers, and a push
    target's fingerprint and secret

  A lost upload is uncertain and never resent.
- `Images.download/4` agrees with the pinned `GetImageFile` on unified, split
  and OCI exports: names, sizes, bytes and native errors. A fingerprint
  mismatch, a missing filename and a misordered split export fail. A split
  export with only a metadata sink is refused before any byte is written.
- `ExportImage` pushes to an approved target with aliases and profiles and
  requires `images_push_relay`.
- `Images.copy(target, source, image, opts)` copies by pull (the default), push
  or relay. It agrees with the pinned `CopyImage` on every request, body and
  header: secrets, aliases (`copy_aliases` and explicit), profiles,
  `auto_update`, `public` and the image type.

  ```elixir
  {:ok, copy} =
    Images.copy(target, source, image,
      mode: "pull",
      approved_origin: "https://source.example:8443",
      aliases: [%{"name" => "base"}]
    )

  {:ok, copy} = Images.wait_copy(copy, timeout: 600_000)
  ```

  Pull and push need `:approved_origin`, the exact HTTPS origin of the side the
  other backend connects to (the source in pull mode, the target in push
  mode). A Unix peer, a missing origin or any other origin is refused with
  `:unapproved_copy_origin` before any request. Relay works over either
  transport and stages bytes through the host's `:relay` adapter. A profile
  override needs `image_copy_profile` on the target before any request.
- `Images.copy/4` returns an `ImageCopy` with the bound `source` and `target`
  operation handles and performs no cleanup:
  - pull: `source` is the download secret (nil for a public image) and
    `target` is the image creation
  - push: `target` is the push token and `source` is the export
  - relay: `target` is the upload
- `Images.wait_copy/2` waits on the operation that drives the copy: the target
  in pull and relay mode, the source export in push mode. It then performs the
  pinned cleanup:
  - once a push export is final, it cancels the token
  - after a successful relay, or a pull against a target without
    `image_create_aliases`, it creates the requested aliases

  It agrees with the pinned `RemoteOperation.Wait` on success, failure and
  cancellation; cancel the driving handle with `Operation.cancel/1`. A local
  deadline performs no cleanup, because the copy may still be running.
- A lost or malformed source, target or alias reply is uncertain and never
  replayed. Every handle already accepted is kept in `response.accepted`,
  including the pull secret operation when its reply has no usable secret, and
  nothing is cancelled. Each alias is sent at most once: the returned copy
  keeps only aliases never sent, and an alias failure names its alias in
  `response.alias`, so waiting again never resends one.
- Malformed option values (aliases without a string name, non-list profiles,
  non-boolean flags) are refused with `:invalid_copy_options` before any
  request.

Approved differences from the pinned client:

- Cleanup is explicit in `wait_copy/2`, not inside `copy/4`.
- When the push export fails, the token handle is kept and not cancelled;
  cancel it with `Operation.cancel/1`.
- A push to a source without `images_push_relay` is refused before the token
  request. The pinned client creates the token, fails the export guard and
  cancels the token.
- A failed or cancelled relay is reported as the native failure. The pinned
  relay reports success, because `remoteOperationError(msg, nil)` is nil.

Approved exclusions:

- the `?public` documentation views
- the pinned `/dev/incus/sock` download path
- trying each address a server advertises
- cluster forwarding beyond host project and target routing

OCI and SimpleStreams sources are certified with S11 and S12 (below).
Real-daemon image acceptance is separately recorded.

The OCI image server (stream contract S11) is **certified** by
`s11_oci_image_server_v1` (2026-10-31), matching the pinned `ProtocolOCI`
client behind the explicit host adapter. A resolved `OCI` value can be the
source of `Images.copy/4` and of `ImageInstances.create/5` and `rebuild/6`, as
the pinned `CopyImage`, `CreateInstanceFromImage` and
`RebuildInstanceFromImage` accept a `ProtocolOCI` source:

- A pull tells the target protocol `oci`, the approved registry origin, the
  registry certificate and the fingerprint (or, for an instance, the alias
  when one is given). OCI images are public, so no secret is requested; a
  private image fails before any request with Go's error.
- `registry_credentials: {username, password}` adds user information to the
  pull's server URL, escaped as Go's `url.UserPassword` escapes it (a `nil`
  password gives Go's `url.User` form). Push and relay copies, and Incus
  sources, refuse it.
- A relay converts through `OCI.image_file/3` into the relay's metadata and
  rootfs sinks and uploads a split image, so it needs both staging sinks.
- A push fails like Go: the target's push token is requested, the copy
  returns "Exporting images is not supported with OCI registry" and the token
  is cancelled.

Approved differences: a failed lookup is not cached for a later `image/2`,
`alias_architectures/4` keys by the host-supplied local architecture, and
registry credentials are a separate option rather than URL user information.
Installed adapter conversion, registry TLS and authentication and real-daemon
pulls remain separately recorded.

A refreshed `SimpleStreams` value can likewise be the source of
`Images.copy/4`, `ImageInstances.create/5` and `rebuild/6`, as the pinned
callers accept a `ProtocolSimpleStreams` source (S12):

- A pull tells the target protocol `simplestreams`, the approved origin, the
  explicit certificate and the fingerprint (or, for an instance, the alias when
  one is given). SimpleStreams images are public; a private image fails before
  any request with "Private images aren't supported by the simplestreams
  protocol". Registry credentials are refused.
- A relay downloads through `SimpleStreams.image_file/4` into the relay's
  sinks and uploads a unified or split image named after the image filename.
- A push requests the target's push token, returns "Exporting images is not
  supported by the simplestreams protocol" and cancels the token.

Target requests and the image files fetched agree with the unchanged pinned
callers on Unix and mutual HTTPS targets.

Consoles (stream contract S02) are **certified** by `s02_console_v1`
(2026-10-28). It completes console attachment
(`POST /1.0/instances/{name}/console`) and the operation WebSocket
(`GET /1.0/operations/{id}/websocket`) on Unix and mutual HTTPS:

- `Session.console/3` (static) and `DynamicConsole.open/4` (repeated
  attachments) agree with the pinned `ConsoleInstance` and
  `ConsoleInstanceDynamic` on every request, channel and client frame:
  - the `InstanceConsolePost` body, with the `console` type by default, `vga`,
    width and height, and `force`
  - the `console` extension, and `console_vga_type` and `console_force` before
    dispatch
  - the control channel opens before channel 0
  - window-resize control text, binary data and the empty-text write barrier
  - the `1000 "Detaching from console"` close frame on the control channel
    when the host closes the console
- A static console opens only the control channel and channel 0, and ignores
  any other channel. `Session.output/1` reads channel 0 for a console.
- Native 400/403/404 rejections are preserved. A reply without a control
  secret fails as in the pinned client.
- A lost or malformed POST reply is uncertain and never replayed. A missing or
  malformed channel secret fails closed with `:invalid_stream_metadata` and the
  accepted operation, before any channel opens. A rejected data channel
  returns `:stream_negotiation` with the accepted operation and detaches the
  control channel already open.
- Invalid bodies and options fail with `:invalid_console_arguments` before any
  request.

Approved differences from the pinned client:

- Hosts drive the channels: they send and receive frames, write barriers,
  resize and detach. There is no `Control` callback, `ConsoleDisconnect`
  channel or `ws.Mirror`.
- Local arguments are checked before the POST. The pinned client sends the
  POST and only then rejects a nil `Terminal` or `Control`, leaving the
  accepted console without a client.
- A missing or empty channel secret opens no channel. The pinned static
  helper dials channel 0 with an empty secret.
- A rejected data channel detaches the control channel. The pinned helper
  leaves it open.
- Detaching ends each data channel with a close frame. The pinned mirror
  closes the socket after the echoed barrier.

Approved exclusions:

- the `?public` documentation view of the operation WebSocket
- cluster forwarding beyond host project and target routing

The daemon acts only on `window-resize`; other bounded JSON control messages
are sent as given. Real-daemon console acceptance is separately recorded.

Raw SFTP/NBD upgrades (stream contract S08) are **certified** by
`s08_raw_upgrades_v1` (2026-10-29). It completes instance NBD
(`GET /1.0/instances/{name}/nbd`) and custom volume NBD
(`GET /1.0/storage-pools/{pool}/volumes/{type}/{name}/nbd`) on Unix and mutual
HTTPS. The two SFTP rows are also linked to typed SFTP (S09) and complete with
its certification.

- `Incus.sftp/2`, `nbd/3`, `volume_sftp/4` and `volume_nbd/5` agree with the
  pinned `GetInstanceFileSFTPConn`, `GetInstanceNBDConn`,
  `GetStoragePoolVolumeFileSFTPConn` and `GetStoragePoolVolumeBlockNBDConn`:
  - the request path, `reuse=1` and `writable=1`, project and target routing,
    and the `Upgrade` and `Connection` headers
  - empty, long and special-character names, escaped like Go's
    `url.PathEscape` and sent unchecked so the server answers natively
  - the bytes received after the 101 response and the bytes written
  - backend half-close over Unix, after which writes still reach the server
- Only the pinned extension guards run before I/O: `instance_nbd`,
  `custom_volume_sftp` and `storage_volume_nbd`. Instance SFTP has none.
  `reuse` and `writable` must be booleans, standing in for Go's typed
  arguments.
- Native rejections match the pinned error and are sent once.
- Existing evidence is linked: coalesced bytes, caller loss, lifetime, byte
  and handshake bounds, blocked-write caps and bad upgrade framing.

Approved differences from the pinned client:

- Protocol bytes that arrive with the 101 response are kept. The pinned
  `rawConn` discards them.
- Over mutual HTTPS, a backend half-close ends the connection, because OTP
  TLS closes on the peer's `close_notify`. Later writes return
  `:write_closed` and bytes already received stay readable. A Go `tls.Conn`
  can keep writing; incusd's `UpgradeResponse` never half-closes, so a real
  daemon never triggers this.

Approved exclusions:

- cluster forwarding beyond host project and target routing
- real-daemon NBD export and SFTP file semantics, which stay with separately
  recorded acceptance. The NBD payload protocol is caller-owned.

`RepairInstance` (`name`, body `%{"action" => "rebuild-config-volume"}`,
`instances_debug_repair`) sends the daemon's registered
`POST /1.0/instances/{name}/debug/repair`. The REST document lists this route
as GET, but the client never sends it that way.

The `initial_mutation_lifecycle_v1` fixture scope covers eight existing B01 methods:
CreateInstance, UpdateInstance (including a separate restore body),
UpdateInstanceState, DeleteInstance, CreateInstanceSnapshot,
DeleteInstanceSnapshot, DeleteImage and DeleteOperation. Seven asynchronous pairs
compose their native accepted handle with typed GetOperationWait `/wait` snapshots
for running, success and failure. Cancellation DELETE is synchronous acknowledgement;
Operation.cancel's authoritative may_cancel/completion-race preflight has independent
fixtures and is not claimed identical to Go Cancel orchestration. Local lifetime
ending after acceptance retains the caller's bound handle and never issues remote
cancellation or replays the mutation. Both Unix and mutual HTTPS have named-Go
request/result comparisons, applicable PUT ETags, native rejection and malformed/
lost-reply evidence. Existing stalled-wait cleanup tests are linked separately.
The 28 scoped contracts (27 methods and connect/2) live within partial endpoint rows; other bodies/
source/state/error/cluster variants and backend effects remain open. These fixtures
neither export tools nor prove real-daemon mutation effects.

The `core_inspection_v1` scope adds nine existing instance/state/snapshot/image/
operation reads and `connect/2` discovery. Both transports have fixed populated/
empty DTO fields, native 403/404, type guards, routing/binding, response bytes,
readiness and deadline/cancellation peer-cleanup evidence. Grouped operations are
compared without cross-group ordering. Discovery's RawQuery transport differential
and independent required-field/version guards are distinct from named GetServer
DTO parity. Additional selectors/types/fields/errors and real-backend acceptance
remain open; this evidence alone does not export shared operations/tools.

HTTP receive expiry uses the remaining absolute request budget and reports a
local deadline even when the socket timeout beats the outer guard. Premature EOF
remains a response failure. A possibly dispatched mutation still reports uncertainty;
local timeout never proves cancellation or authorizes automatic replay.
