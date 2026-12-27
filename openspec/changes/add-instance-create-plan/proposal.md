# Proposal: a plan for instance creation

## Why

A host that governs agents must know what a create will do before it allows or approves it, and must then submit exactly that. `incus_instance_create` cannot offer this. It passes image aliases and profile names to Incus, which resolves them at creation. An alias that moves or a profile that is edited after approval changes what is created. The restricted-input check also sees only the caller's own config and devices, not what a profile adds.

## What Changes

- Add `Opsmaru.Incus.Operations.InstancePlan` with two steps for `incus_instance_create`:
  - `prepare/2` reads from Incus and changes nothing. It returns one canonical plan, its SHA-256 digest and the effects a policy has to judge.
  - `submit/3` takes the plan and the admitted digest, and refuses if they do not match. It sends one create request with the full image fingerprint, the expanded config and devices, and an empty profile list.
- Add the optional host callback `image_source/2`, which supplies a client for a host-approved image remote. Preparation needs it to turn a remote alias into a fingerprint.

`Composite.run/3`, the operation descriptors, their schemas and the `tama-operations/1` documents do not change.

## Impact

- Affected specs: `incus-operations`.
- Hosts that do not call the new module need no change. A governed host stores the plan, evaluates its effects and passes the plan back. It also keeps its own record that prevents a second submission.
- An instance created from a plan has no profiles. Later edits to a profile do not reach it.
