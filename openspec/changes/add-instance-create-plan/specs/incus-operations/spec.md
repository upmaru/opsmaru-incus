## ADDED Requirements

### Requirement: Read-only instance create plan

The library SHALL offer a preparation step for `incus_instance_create` that accepts the operation's input, applies the same scope, schema and host authorization, and sends only read requests to the backend. It SHALL return one canonical plan with the project, instance name and type, the full image fingerprint and remote, the ordered profiles with their config and devices, the explicit config and devices, the description, the ephemeral flag and the start flag, together with the plan's digest. Omitted profiles SHALL resolve as Incus resolves them. Preparation SHALL refuse input it cannot resolve to one image of the requested type, and images whose config Incus derives after the request.

#### Scenario: Same input, same state

- **WHEN** the same input is prepared twice against unchanged backend state
- **THEN** both plans and digests are equal

#### Scenario: Alias

- **WHEN** the input names an image by alias, locally or on a host-approved remote
- **THEN** the plan holds the full fingerprint the alias points to, and not the alias

#### Scenario: Ambiguous or unresolved image

- **WHEN** a fingerprint prefix matches several images or an alias does not exist
- **THEN** preparation is refused and no write reaches the backend

#### Scenario: Profiles omitted

- **WHEN** the input names no profiles
- **THEN** the plan lists the profiles stored with the image in the project, or `default` if the project does not hold the image

### Requirement: Effects of a plan

The library SHALL derive from a plan the values that a policy evaluates: project, image fingerprint and remote, instance type, profile names, networks, expanded config keys, expanded devices with their type and host path, and CPU and memory limits. Each config key and device SHALL carry the library's restricted classification. A limit that is missing, relative or not enforced SHALL be reported as unbounded.

#### Scenario: Privileged setting in a profile

- **WHEN** a requested profile sets a restricted key or adds a device with a host path
- **THEN** the effects name that key or device, its host path, and that it is restricted

### Requirement: Exact plan submission

The library SHALL submit a plan only when its digest equals the admitted digest that the host supplies, the caller has the operation's scope, the host authorizes the plan, the host still provides the same image remote, and the host allows every restricted setting in the expanded config and devices. The request SHALL name the image by its full fingerprint, carry the expanded config and devices and an explicitly empty profile list, and be sent at most once per call. Every refusal SHALL happen before any write.

#### Scenario: Alias moved or profile edited after preparation

- **WHEN** an alias moves or a profile changes between preparation and submission
- **THEN** the backend receives the prepared fingerprint, config and devices, and no alias or profile name

#### Scenario: Changed plan

- **WHEN** any value of the plan differs from what the admitted digest covers
- **THEN** submission is refused before backend access

#### Scenario: Denied host path

- **WHEN** a plan holds a device with a host path, from the input or a profile, and the host does not allow it
- **THEN** submission is refused before backend access

#### Scenario: Lost response

- **WHEN** the connection fails after the create may have been accepted
- **THEN** the result is uncertain and the create is not sent again

### Requirement: Unchanged direct operation

Adding plans SHALL NOT change the descriptors, schemas, documents or requests of `incus_instance_create` for hosts that run it directly.

#### Scenario: Existing host

- **WHEN** a host runs `incus_instance_create` as before
- **THEN** its input, result and native request are the same as without plans
