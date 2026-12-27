# Project instructions

Use the pinned mise Elixir/OTP, Go and Node/OpenSpec tools. opsmaru-incus is a pure Elixir library (`:opsmaru_incus`) providing the portable native Incus client consumed by Macus and central Opsmaru. Keep it a library: no application callback, endpoint, repository, listener, credentials, runtime state or backend connection may start merely because a host loads or starts the dependency. Hosts supply connections, verified identity and readiness explicitly on every call.

Incus remains the canonical workload backend. Never implement its workload manager, invoke a host VM CLI, probe local Incus sockets or add Apple virtualization, Macus, Phoenix, Ecto, durable task or central-service code here. The optional native gateway, the shared Incus operation definitions and their executors, and the `tama-operations/1` documents describing those operations live here; Plug and Cowboy stay optional dependencies so client-only consumers compile without them. This library ships no MCP tools: hosts such as Macus index the documents with tama-dex and expose them through their own `search`/`execute` tools, and tama_dex is only a dev/test dependency here. Preserve native routes, queries, ETags, errors, operation identity and streaming/upgrade semantics; never replay a possibly accepted mutation.

Use OpenSpec for substantial behavior changes and validate planning before implementation. Keep `priv/incus/coverage.json` truthful: every supported reference entry needs implementation and differential evidence; partial slices stay visibly incomplete and raw-proxy success never counts as typed-client evidence. Distinguish fixture checks, the isolated consumer build, explicit real-Incus acceptance and consumer-owned Macus hardware acceptance. Do not advertise complete client parity before it is verified.

Run `mise trust` and `mise install` for the checkout. Canonical checks are `mise run check` and `mise run check:reference`; `mise run check:consumer` builds the Hex package and verifies it in fresh consumers. Real-backend acceptance requires explicit opt-in, an isolated project and private credentials; never run tests against production data or commit ignored `_build`, `deps`, `.integration`, secrets or acceptance state.

## Git Flow

Use `develop` for integration and `main` for released history. Before creating a branch, check existing branches, open PRs and concurrent work for overlap. When updating an existing PR, keep its branch and base unless the user requests a change.

- For features, routine fixes, documentation and OpenSpec changes, create `feature/<description>` from the latest `develop`. Push the feature branch and target `develop` in the PR.
- Start `release/<version>` from `develop` and `hotfix/<description>` from `main`. Target `main` first, then bring the released changes back to `develop`.

Use these names even when an agent defaults to a prefix such as `codex/` or `pi/`. Include the branch and PR base in handoffs. Leave merges, release tags and publication of releases to the user unless explicitly authorized.

## Package releases

Hex is the only distribution route for the package. Merging a `release/<version>` pull request into main publishes it: the release workflow publishes to Hex, then tags the merge `v<version>` and creates that tag's GitHub Release (`.github/release-runbook.md`). Pushing a `v*` tag publishes nothing. The release workflow may also attach the tama-dex cassette, its SHA-256 and a provenance attestation to the GitHub Release; that derived data is never shipped inside the package. Do not finish/merge branches, create release tags or publish packages without user authorization.

## Pull requests

Open agent-authored pull requests as drafts. If an agent opens a pull request as ready by mistake, convert it to a draft. When the change is ready for hosted review, mark the pull request Ready for review yourself before starting the Greptile review loop. Respect a user request to keep a specific pull request in draft. If Greptile does not start automatically, comment `@greptileai review`. Address review feedback, reply in each GitHub thread, and resolve it after addressing it. Request another hosted review after fixes if Greptile is idle. Verify Greptile 5/5 on the current head, green CI, and zero unresolved threads before an authorized merge. Leave design proposals for Zack to merge.
