## ADDED Requirements

### Requirement: Disk size in the effects of a plan

The effects of a plan SHALL report `disk_bytes` among the limits: the stated size of the storage that Incus makes for the instance itself, after profiles and the request are expanded. For a container that is the size of the root disk. For a virtual machine it is the size of the root disk and of its state volume together.

An amount that is not stated SHALL be `nil`, which means "not known". The library SHALL NOT report 0, a default of Incus or a default of the storage pool in its place. Disks that use an existing volume, memory or a path of the host SHALL NOT be counted and SHALL stay visible among the devices.

#### Scenario: Size from a profile

- **WHEN** a requested profile gives the root disk a size and the request does not name that device
- **THEN** `disk_bytes` is that size in bytes

#### Scenario: Request replaces the disk of a profile

- **WHEN** the request names the root disk of a profile again with another size, or with none
- **THEN** `disk_bytes` is the size in the request, or `nil`

#### Scenario: No stated size

- **WHEN** the root disk has no size, or a size of 0
- **THEN** `disk_bytes` is `nil`, also if the storage pool has a default size

#### Scenario: Several disks

- **WHEN** a plan has a root disk with a size, a volume that exists already and a memory mount with a size
- **THEN** `disk_bytes` is the size of the root disk only, and the devices list all three

#### Scenario: Virtual machine without a state size

- **WHEN** a virtual machine states the size of its root disk and not that of its state volume
- **THEN** `disk_bytes` is `nil`

### Requirement: Amounts of an existing instance

The library SHALL return the same amounts as in the effects of a plan for an instance as Incus answers it, from its expanded config and devices, and without a request to the backend. An amount SHALL be `nil` if the answer lacks the expanded values. `disk_bytes` SHALL be `nil` while a changed size of an existing instance has not been applied.

#### Scenario: Instance made from a plan

- **WHEN** an instance has the expanded config and devices of a plan
- **THEN** its amounts equal those in the effects of the plan

#### Scenario: Size waits for the next start

- **WHEN** Incus marks a new size of the root disk as not applied yet
- **THEN** `disk_bytes` is `nil`

### Requirement: Unchanged plans

Reporting the disk size SHALL NOT change the format, the content or the digest of a plan, or the request that submits it.

#### Scenario: Stored plan

- **WHEN** a plan was prepared and stored before this change
- **THEN** its digest is still valid, it can be submitted, and its effects now include `disk_bytes`
