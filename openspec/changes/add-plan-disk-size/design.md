# Design

## What Incus does with a size

These facts come from the pinned Incus source, v7.0.1. The same code in v7.5.1 behaves alike.

| Fact | Source |
| --- | --- |
| The root disk is the one device with type `disk`, path `/` and no `source`. Two of them are an error | `IsRootDiskDevice`, `GetRootDiskDevice`, `internal/instance/device.go` |
| Only the root disk and a `tmpfs:` or `tmpfs-overlay:` mount can have a `size`. The size of the last two limits memory | `validateConfig`, `internal/server/device/disk.go` |
| A disk with a `source` in a pool uses a volume that has to exist. A create does not make one | same |
| Without a size, the pool's `volume.size` holds, then 10 GiB for block storage, otherwise no limit | `ConfigSize`, `internal/server/storage/drivers/volume.go` |
| A size of 0 is treated as no size | same |
| A virtual machine has a second volume for its state, limited by `size.state`. Without one, Incus uses a default of its own | `SetInstanceQuota`, `internal/server/storage/backend.go` |
| A new size that cannot be applied while the disk is in use waits for the next start. `volatile.<device>.apply_quota` says so | `Update`, `internal/server/device/disk.go` |
| Without a root disk, Incus adds one without a size | `instancesPost`, `cmd/incusd/instances_post.go` |

Incus counts `limits.disk` of a project from the same two keys (`getInstanceLimits`, `internal/server/project/permissions.go`). It differs in one point: it adds 500 MiB for a virtual machine without `size.state`, and its source notes that this can be wrong.

## Decisions

1. **`disk_bytes` is the stated size of the instance's own storage.** For a container that is the `size` of the root disk. For a virtual machine it is `size` and `size.state` together.
2. **What is not stated is `nil`.** `nil` means "not known", as for the other two amounts. This covers:

   | Case | Why no number is certain |
   | --- | --- |
   | No `size`, an empty one, or 0 | The pool or the storage driver decides, or nothing limits it |
   | No root disk, or two | Incus adds one without a size, or refuses the create |
   | A virtual machine without `size.state` | The default belongs to the Incus version and the storage driver |
   | A value that Incus does not read as a size | There is no amount |
   | Only `initial.size` | Incus documents that `initial.` options do not set the size of a volume |
   | An existing instance whose new size is not applied yet | The disk still has the old size, and the answer does not say which |
   | An answer without the expanded config or devices | They hold the amounts, also those from profiles |

3. **The pool's default is not looked up.** It is not part of the plan, so it can change between the approval and the create. The operator of the pool can also change it at any time.
4. **Other disks do not count, and do not make the amount unknown:**
   - A volume that exists already takes no new space through the create. If it were counted, a volume used by two instances would count twice.
   - A `tmpfs:` mount uses memory.
   - A path of the host is reported as `host_path` and is restricted.

   Each of them stays visible in the `devices` of the effects.
5. **The pool does not matter for the amount.** A root disk in another pool counts the same. The effects name no pools, today as before.
6. **`limits/1` takes the instance and not its name.** A host that adds up a project reads all instances with one request. A request for each instance would be slower and would see different moments. The function uses the expanded values that Incus answers, so sizes from profiles are included.
7. **One function computes both.** A plan and the instance made from it give the same amounts, because both go through the same code. Only a size that is not applied yet is looked at for an existing instance alone: a create applies its size at once, whatever the request says about it.

## What the amount does not say

- It is what was stated, not what is used or free.
- Snapshots can take more space, depending on the storage driver.
- **A pool of the driver `dir` keeps a size for a container only if its file system supports project quotas.** Otherwise Incus logs a warning and the container can write more. Neither the plan nor the instance shows this. A host that relies on the amount has to know its pools.
- Volumes are not in the amount of any instance. A host that wants them in a sum has to count them itself.

## What only a real Incus can confirm

- An instance created from a plan answers with the same three amounts.
- A size that waits for the next start gives `nil` until then.
