# Tasks

## 1. Plan

- [x] 1.1 Resolve the project, image and profiles with read requests only. Test a local alias, a unique and an ambiguous fingerprint prefix, an unresolved alias, a wrong image type, an OCI image, a SimpleStreams remote, omitted profiles and a missing profile, and count zero writes.
- [x] 1.2 Build the canonical plan and digest. Test equal digests for equal state and a changed digest for each changed value.
- [x] 1.3 Derive the effects. Test restricted keys and host-path devices that come from a profile, networks, and bounded and unbounded limits.

## 2. Submission

- [x] 2.1 Submit the plan as one create request. Test an alias moved and a profile edited after preparation, a changed plan, denied restricted settings, a changed remote, a missing scope, a lost response and a native refusal, and count submissions.
- [x] 2.2 Decode the submitted request with the pinned Go types. Verify that the empty profile list survives decoding and forwarding, and that a missing one does not.

## 3. Compatibility and documentation

- [x] 3.1 Verify that the descriptors and operation documents are unchanged.
- [x] 3.2 Document the two steps, the host callback, the effects and the limits of a plan. Add the changelog entry. Run `mise run check`, `mise run check:reference` and `mise run check:consumer`.

## 4. Real Incus (opt-in, separate approval)

- [ ] 4.1 Confirm the three facts under [What only a real Incus can confirm](design.md#what-only-a-real-incus-can-confirm) in an isolated project.
