# ADR-0027: Agents push through an AME GitHub App from M1

- Status: Accepted (owner, 2026-12-14)
- Date: 2026-12-14

## Context

Since the PDR-0011 amendment, each identity owns a repo, and each box's `gh` login is that identity's own account. That causes two problems:

- The owner reviews `ame` as user-a, the PR author. GitHub doesn't let an author approve their own PR, so a required code owner review can't pass (ADR-0024 note). `main` requires no approvals today.
- The box's `gh` login has admin rights. An agent could merge a PR or edit the ruleset with a command that the merge guard hook doesn't match, for example a raw `gh api` call with a variable in it.

The roadmap planned a "widening App" for M2. M1 needs a narrow part of it sooner.

## Decision

- One AME GitHub App, installed on each identity's account, scoped to the repos that identity owns.
- The App's permissions: contents (write), pull requests (write), issues (write), and metadata (read). No administration, no workflows, and no ruleset bypass.
- A token sidecar in each box pod holds the App's private key. It writes an installation token to a file in a volume that it shares with the box container, and refreshes it before the token expires. The box container mounts only the token volume, never the key. This is the same pattern as the Tailscale sidecar.
- In the box, `git` and `gh` read the token file through a credential helper. PRs show the App as author. Commits keep the identity's name and email, and the run trailers.
- Branch protection on `main` requires one code owner review and a review of the latest push. The owner reviews as user-a, which is not the App, so the review counts.
- The merge guard hook stays as a second guard.

## Alternatives

- **A third GitHub account** that only the owner uses, named as code owner. Simple, but it adds an account to manage, and the box login keeps its admin rights.
- **No required review in M1.** Nothing to build, but the admin token stays in the box, and the constitutional paths rely on the owner's attention.

## Consequences

- If spike S4 in DDD-0002 fails, M1 uses "no required review" and this decision moves to M2.
- Attribution changes: GitHub shows the App as PR author. The identity shows in commit authors and run trailers. The trailer lint and the metrics must read those, not the PR author.
- The App's private key is one more secret. It lives in `<homelab-repo>`'s sops files and reaches only the sidecar.
- The owner's `gh` login no longer needs to be in boxes, which removes the most powerful credential a box holds.

## Note (2026-12-14): where the key lives, proposed by the design review

The [M1 design review](../reviews/m1-design.md) found two problems with a key in each box pod. The box owner's role can exec into any container of the pod, so a stolen OIDC kubeconfig reaches the key. One App key also mints tokens for every installation, so the key in user-a's pod can write to user-b's repos. The proposed change, pending the owner's review of that PR:

- One minter holds the private key, in a namespace that no box owner can read or exec into.
- For each box, it mints an installation token limited to that identity's repos, and writes it as a Secret in the box namespace. The box mounts that Secret. The owner's role reads no Secrets (ADR-0028 note).
- The ruleset on `main` also dismisses stale reviews. Auto-merge is off. A tag ruleset lets only the owner create, move or delete `v*` tags.
- The seed removes each box's old `gh` login, and DDD-0002 checks it.
