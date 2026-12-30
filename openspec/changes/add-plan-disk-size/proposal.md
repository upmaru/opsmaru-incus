# Proposal: the disk size of a planned and an existing instance

## Why

A host that compares amounts before it allows a create sees the CPUs and the memory of a plan, but not the disk. It also has no way to read the same amounts for the instances that exist already, so it cannot add them up without its own copy of the rules.

## What Changes

- The effects of a plan report `disk_bytes` next to `cpu` and `memory_bytes`.
- Add `InstancePlan.limits/1`. It returns the same three amounts for an instance as Incus answers it, and sends no request.
- **An instance without a stated disk size has the amount `nil`, which means "not known".** It is never 0, and never a default of Incus or of the storage pool.

The plan, its format, its digest and the submitted request do not change.

## Impact

- Affected specs: `incus-operations`.
- `effects["limits"]` has a new key. A host that accepts only the keys it knows has to add `disk_bytes` before it uses this version.
- The operation descriptors, their schemas and the `tama-operations/1` documents do not change. `priv/incus/coverage.json` does not change either, because no native operation is added.
