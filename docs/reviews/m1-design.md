# M1 design review

- Date: 2026-12-14
- Scope: [DDD-0002](../design/ddd-0002-m1-attended-self-building.md), [ADR-0027](../adr/0027-agents-push-through-a-github-app.md), [ADR-0028](../adr/0028-box-owners-get-a-narrow-role.md), and the live config on ame0, GitHub and `<homelab-repo>`
- Method: a red-team read of the records, then read-only checks of the live config. Nothing changed on ame0.

## Summary

The design closes the M0 findings, but four paths still let an agent reach the owner's floor or the owner's other hosts. Two of them exist today and do not depend on M1. Each one needs a fix or a decision before the seed starts.

1. **The shared builder.** Boxes would be trusted Nix users on the builder VM that also builds every x86_64-linux closure the owner deploys to ame0. A trusted user can put any content under any store path name. So a box can plant the output of ame0's next system build, and the owner deploys it.
2. **The homelab repo has no branch protection.** It is a private repo on a free plan, so GitHub offers neither rulesets nor protection. A merge to its `main` deploys several hosts automatically. `box-user-b` holds user-b's `gh` token today, with admin rights, and can push to `main` with any command that the merge guard does not match. Its pull requests also run on a self-hosted CI runner on the LAN, outside the box's NetworkPolicy.
3. **The admin token stays in the box.** user-a's `gh` OAuth token is in `~/.config/gh/hosts.yml` on the box's home volume. ADR-0027 adds an App token, but nothing in the design removes the old token.
4. **The App key is reachable.** ADR-0028's role allows reading the namespace and exec into any container of the pod. That includes the token sidecar and the Secret that holds the App's private key. One App key also mints tokens for both identities' installations.

## Findings

Ranked by impact. "Fix" says what this review folds into the records. "Decision" points to an open decision in DDD-0002.

| # | Severity | Finding | Evidence | Fix or decision |
|---|---|---|---|---|
| R1 | Critical | Boxes as trusted users on the shared builder can poison the owner's floor builds (T11). | The owner's Mac sends all x86_64-linux builds to the builder VM. The DDD makes `nix-remote` a trusted user there. Trusted users can import unsigned paths. | Decision D2. |
| R2 | Critical | `<homelab-repo>` has no branch protection, and merges to `main` auto-deploy hosts. A box with a write token reaches production and ame0's config (T12). | `rulesets` and `branches/main/protection` both answer "Upgrade to GitHub Pro". The repo's deploy workflow runs on every push to `main`. `can_approve_pull_request_reviews` is on. Pull request CI runs on a self-hosted runner on the LAN. | Decision D3. T5's control ("`layers/` is a constitutional path") can't be enforced until D3 is done. |
| R3 | Critical | user-a's admin OAuth token stays on the box's home volume after the App lands (T13). | `~/.config/gh/hosts.yml` holds an `oauth_token` in `box-user-a`. The home volume survives image changes. | A seed step and a DoD item: log out in each box, delete the file, and check that `gh api user` fails without the App token. |
| R4 | High | A stolen OIDC kubeconfig can read the App key, and one key serves both identities (T14). | ADR-0028 allows "reading the namespace" and exec. Exec can target any container. Today the owner's OIDC user can `get secrets` in the box namespace. | Amend ADR-0027: the token minter runs outside the box namespaces, and each box gets only a token for its own repos. Amend ADR-0028: no `get`, `list` or `watch` on Secrets. |
| R5 | High | The App can move refs and merge outside the hook's text match (T15). | The ruleset covers only the default branch. `allow_auto_merge` is on. `contents: write` can create tags and call the merge API. | Tag ruleset for `v*`, auto-merge off, approval of the latest push, stale reviews dismissed. Promote only commits on `main`: GitHub serves an archive for any commit, also from an unmerged branch. |
| R6 | High | The host firewalls in T3 run inside VMs where agents are root. | cluster-admin on ame-stg is root on its node. A trusted Nix user is root-equivalent on the builder. | Move the filters to the hypervisor's per-VM firewall, outside the guest. Drop the restricted sudo rule from S3, because it adds nothing over cluster-admin. |
| R7 | High | Per-identity scoping is not in the code. The DDD gives the builder, ame-stg and their egress only to user-a. | `extraBoxEgress` applies to every box. Both identities list `teams = [ "ame" ]`. | `mkAme` keys egress and credentials by identity. S2 checks that `box-user-b` can't reach the builder or ame-stg. |
| R8 | Medium | KM v0 access is unstated, and KM is a prompt-injection channel (T16). | One private repo in both boxes, but an App installation reaches only its own account's repos. `/resume` reads past run records as context. | Decision D4 (one repo per circle) and spike S8. `/resume` treats run records as data. |
| R9 | Medium | The CODEOWNERS list misses files that hold the box's guards. | `lib/mk-ame.nix` (NetworkPolicy, RBAC, Pod Security), `lib/box-image.nix`, `lib/claude-code.nix`, `lib/deploy.nix`, `flake.lock`, `CLAUDE.md`, skills and this process aren't listed. | The owner reviews every PR in M1, so CODEOWNERS names the owner for `*`. The constitutional list stays as the reason, not the scope. |
| R10 | Medium | Several DoD items are not testable as written. | "Works as D1 says" has no test. The exit measurement reads an API audit log that ame0 does not write. | Rewrite as negative tests (S10), and turn on the API audit log on ame0 in the seed. |
| R11 | Low | The staging test key is public. A profile mix-up would put it on real boxes. | The DDD puts the staging keypair in this public repo. | An assertion: the `homelab` profile never contains a staging key. |
| R12 | Low | Box egress reaches the home's public address, so port-forwarded services answer. | The NetworkPolicy blocks private ranges only. | Add the public address to S2's probe list. Accept for M1 if only intended services answer. |
| R13 | Low | With "approve the latest push", an owner's fixup push to a box PR can't be approved by the owner. | GitHub's rule. | Note in S4. The owner asks the agent for fixups instead of pushing. |

## What holds

- Boxes can't reach the tailnet. The Tailscale sidecar runs in userspace mode, and the box container doesn't share its socket or its process namespace.
- The box pod does not share a process namespace, so the box can't read a sidecar's files through `/proc`.
- The `ame` repo has `can_approve_pull_request_reviews` off and read-only default workflow permissions, and it has no workflows yet.
- `<homelab-repo>` pins `ame` by commit, with a hash, not by a tag.

## Not checked

- The hypervisor's free memory and CPU for ame-stg and a second builder. Spike S11 covers it.
- The scopes of user-b's token in `box-user-b`. The owner's OIDC user can't read that namespace, which is correct.
