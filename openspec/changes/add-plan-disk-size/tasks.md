# Tasks

## 1. Amounts

- [x] 1.1 Report `disk_bytes` in the effects of a plan. Test each unit, no size, 0, a size that Incus does not read, no root disk and two, several disks, a root disk from another pool, a volume that exists already, a `tmpfs:` size, a size from a profile, one from the request, a request that replaces the profile's disk without a size, and a virtual machine with and without `size.state`.
- [x] 1.2 Add `limits/1` for an existing instance. Test the same amounts for a plan and the instance made from it, a size that is not applied yet, and an answer without the expanded values.
- [x] 1.3 Compare the sizes with the pinned Go parser.

## 2. Compatibility and documentation

- [x] 2.1 Verify that the plan, its digest, the descriptors and the operation documents are unchanged.
- [x] 2.2 Document the amount, what is not in it, and the new key. Add the changelog entry. Run `mise run check`, `mise run check:reference` and `mise run check:consumer`. All three passed on Ubuntu and macOS in [CI run 52733628595](https://github.com/upmaru/opsmaru-incus/actions/runs/52733628595), for `a19b352` merged into develop.

## 3. Real Incus (opt-in, separate approval)

- [ ] 3.1 Confirm the two facts under [What only a real Incus can confirm](design.md#what-only-a-real-incus-can-confirm) in an isolated project.
