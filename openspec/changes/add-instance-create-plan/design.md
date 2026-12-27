# Design

## The request that Incus cannot change

These facts come from the pinned Incus source, v7.0.1 (`13f39927`). The same code paths in v7.5.1 behave alike.

| Request | What Incus does | Source |
| --- | --- | --- |
| `profiles` missing or `null` | Uses the profiles stored with the image if it is in the local store, otherwise `default` | `instancesPost`, `cmd/incusd/instances_post.go` |
| `profiles: []` | Uses no profile. The code says so, and `CreateInternal` only fills in a `nil` list | same, and `internal/server/instance/instance_utils.go` |
| Forwarded in a cluster | The list stays empty, because the field has no `omitempty` | `InstancePut`, `shared/api/instance.go` |
| Profiles and own config | Profiles apply in order, then the instance's own keys. A device replaces a device of the same name whole | `ExpandInstanceConfig`, `ExpandInstanceDevices` |
| A config key with an empty value | Is not stored, so it does not override a profile | `CreateConfig`, `internal/server/db/cluster/config.mapper.go` |
| `source.fingerprint` without a server | Looks only for that fingerprint. No alias is used | `ResolveImage`, `getSourceImageFromInstanceSource` |
| A fingerprint prefix with a server | Can select an older cached image. A full fingerprint does not | `imageDownload`, `cmd/incusd/daemon_images.go` |

The submitted request therefore has `profiles: []`, the expanded config and devices, and the full fingerprint. A missing list would bring back the default profile.

## Decisions

1. **A separate module, not a new operation.** Agents keep calling `incus_instance_create`. Preparing and submitting are steps of the host, so they are not in the catalogue or the documents.
2. **The plan holds the parts, and the request is derived from it.** It lists the ordered profiles with their content next to the caller's own config and devices, so an approver sees where a setting comes from. `submit/3` expands them with the same function that computed the effects.
3. **The digest is `sha256:` and the hash of the plan as JSON with sorted keys.** The caller of `submit/3` supplies the admitted digest. The plan's own digest is always computed again.
4. **Effects are derived, never stored in the plan.** They name what a policy lists: project, image, instance type, profiles, networks, config keys, devices with host paths, and limits. `restricted` is the library's existing classification, applied to the expanded settings.
5. **Preparation reports restricted settings and submission enforces them.** A policy has to see a restricted setting to refuse it or ask for approval. Submission asks the host through `allow_restricted?/3`, now including what profiles add, before it contacts Incus.
6. **An amount that is not certain is `nil`.** This covers a missing limit, a percentage of the host's memory and a soft memory limit. A virtual machine without limits gets defaults that depend on the Incus version, so they count as missing too.
7. **OCI images are refused.** Incus derives environment, entry point and user from the image after the request, so a plan cannot show them. An OCI registry also has no lookup by fingerprint.
8. **The remote is checked twice.** Both steps ask the host for the remote's server and protocol. If they changed since preparation, submission refuses.

## Not covered by a plan

- Incus copies the image's properties to `image.*` keys. A property of a local image can be edited without changing its fingerprint. The pinned source uses them to refuse a start, to add the agent drive and to choose guest defaults, never to raise privileges.
- A remote server resolves an alias before a fingerprint. Its operator could name an alias after a fingerprint and redirect it. The instance's `volatile.base_image` shows what was used.
- Placement in a cluster, and changes to a network, storage pool or volume that keep its name.
- Storage pools, volumes and disk sizes are in the plan, but not in the effects.

## What only a real Incus can confirm

- An instance created with `profiles: []` has none, and its expanded config and devices equal the plan.
- An approved fingerprint that has been deleted fails without another image being used.
- A profile that is valid for containers and virtual machines can hold a key that Incus refuses on the instance itself. Such a create fails.
