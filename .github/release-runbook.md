# Release runbook

How `opsmaru_incus` reaches Hex and gets its tag and GitHub Release. The
workflow is `.github/workflows/release.yml`, run on every push to `main`. It
publishes only when the push is exactly the merge of one `release/<version>`
pull request from this repository into `main`, where `<version>` is the
`@version` in `mix.exs`. Merging that pull request is the publish decision,
and it needs user authorization (AGENTS.md). Every other push to `main` runs
the verify job, which reports "not the merge of a release/<version> pull
request", and publishes nothing.

Pushing a `v*` tag by hand publishes nothing: the workflow creates the tag
itself once Hex serves the release.

## Routine release

1. Land the work on `develop` through `feature/*` pull requests.
2. From the updated `develop`, create `release/<version>`: set `@version` in
   `mix.exs` and turn the changelog's `## Unreleased` heading into
   `## <version> — YYYY-MM-DD` with real notes (dated, non-empty).
3. Open the pull request `release/<version>` → `main` and merge it with a
   merge commit, so `main` carries the merge commit the workflow checks and
   tags.
4. Approve the staged release on hex.pm when the run asks (below).
5. Merge `main` back into `develop`.

## What the workflow does

The **verify** job (no environment; `contents: read`, `pull-requests: read`)
runs `.github/scripts/release-merge.sh`. It asks GitHub which pull requests
merged the pushed commit, reading again for up to about 100 seconds while
GitHub has not associated the merge yet. It reports a release only when
exactly one merged pull request has this commit as its merge commit, base
`main`, its head in this repository and head ref `release/<version>`. A
release merge then stops with an error, before anything is uploaded, when:

- the head ref's version is not the `mix.exs` version;
- `CHANGELOG.md` has no non-empty `## <version> — YYYY-MM-DD` section;
- the tag `v<version>` already exists at another commit;
- GitHub gives any unexpected answer.

The **hex** job runs only for a release, in the `release` environment, with
`contents: write`, `id-token: write` and `attestations: write`. It:

1. builds the package and reads what Hex already serves
   (`.github/scripts/hex-release-state.sh`, public endpoint, no credentials);
2. uploads only what is missing with `mix hex.publish --yes --wait` (or
   `mix hex.publish docs --yes --wait`), with no `HEX_API_KEY`: the job's
   OIDC token is exchanged for a short-lived token that can publish only
   `opsmaru_incus`;
3. waits until Hex serves the package and its docs
   (`.github/scripts/wait-for-hex-release.sh`);
4. creates the lightweight tag `v<version>` at the merge commit through the
   GitHub REST API when it is missing (`.github/scripts/release-tag.sh`). A
   tag already at the merge is kept; a tag anywhere else stops the run;
5. unless the GitHub Release already has the cassette, builds the tama-dex
   cassette (`.github/scripts/build-cassette.sh`), attests its build
   provenance, and creates the GitHub Release with `gh release create
   --verify-tag` and notes from the changelog section. If the release exists
   without its assets, it uploads them instead. A release that already has the
   cassette keeps it, because hosts pin its SHA-256.

`contents: write` is what lets the job's token create the tag and the GitHub
Release and upload the cassette. The checkout keeps no credentials; the token
goes only to the steps that call GitHub.

## Hex workload identity and the `release` environment

The upmaru organization's workload identity on hex.pm accepts only a workflow
file named `release.yml` running in the `release` environment, shared by all
upmaru repositories: keep both names. Keep the `release` environment's
deployment branch policy limited to the branch `main`, so no other branch or
tag can run a job in it. Add required reviewers to the environment to gate
publishing further.

Until the first release published from a `release/<version>` merge, the
policy also allows the tag pattern `v*`, so the tag-triggered workflow that
was on `main` before can still publish if needed. Remove that rule once a
merge-triggered release has published:

```bash
gh api repos/upmaru/opsmaru-incus/environments/release/deployment-branch-policies --jq '.branch_policies[] | select(.type == "tag")'
gh api -X DELETE repos/upmaru/opsmaru-incus/environments/release/deployment-branch-policies/<id>
```

## Staged publishing

Hex stages each release for an owner's approval. `mix hex.publish --wait`
prints the approval URL, which the workflow also raises as a notice and adds
to the run summary, then waits for the approval, renewing its token. It fails
if the release is rejected or expires. Approve the package and docs at the
printed URL (or https://hex.pm/dashboard/staged-releases).

## Hotfixes

A `hotfix/*` pull request merged into `main` publishes nothing. To publish a
hotfix, give the branch that carries it into `main` the name
`release/<version>`, either by naming the hotfix branch that way or by cutting
a `release/<version>` branch from it, with the version bump and dated
changelog section as above. Merge `main` back into `develop` afterwards.

## Concurrency

All runs share the `release-main` concurrency group with
`cancel-in-progress: false` and `queue: max`: one run executes at a time and
up to 100 wait, so an unrelated push to `main` never replaces a waiting
release run. Waiting runs are not guaranteed to start in push order.

## Reruns and recovery

A rerun of the same run is safe:

- it uploads only what Hex does not serve, so if an earlier run's staged
  release is still waiting, approve or reject it first;
- a tag already at the merge is kept;
- a GitHub Release that already has the cassette is left alone.

When a run stops because the tag exists at another commit, find out why
before doing anything: a release never moves a tag. Never use
`mix hex.publish --replace`.

A workflow change cannot be fully proven before a real release merge; check
the first run after any change to this workflow end to end.
