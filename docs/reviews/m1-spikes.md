# M1 environment spikes

- Date: 2026-12-14 and 2026-12-15
- Scope: the assumptions S1 to S11 in [DDD-0002](../design/ddd-0002-m1-attended-self-building.md), as revised by the [M1 design review](m1-design.md) and decisions D1 to D4
- Method: one thread on the owner's Mac ran each spike against the live hosts. Test work ran in scratch namespaces on ame0 (`spike-a` and `spike-b`), on a scratch NixOS VM on the hypervisor, and on two scratch repos and a test App in user-a's GitHub account. The real boxes were touched only for S5: a logging hook in `box-user-a`.

## Summary

All eleven spikes have results, and none fails. S5 has a gap: the `SessionEnd` hook fired for every session that ended, but stopping a session doesn't end it, and an idle session didn't time out in 18 hours. No spike changes a decision. Seven findings change the seed's build steps, and the design now includes them:

1. Stopping a Remote Control session ends only the current turn. Idle sessions stay alive for at least 18 hours. Run record capture can't wait for `SessionEnd` alone (S5).
2. A Secret volume shows a new token in the pod about two minutes after the minter writes it. The minter must refresh well before expiry and must not revoke the old token. Tools must read the token file on every call (S4).
3. A new pod reaches private ranges for up to a second before the NetworkPolicy applies (S2).
4. The hypervisor's per-VM firewall needs the datacenter firewall on. The owner allowed that on 2026-12-15. It runs with accept-all policies, so only guests with their own rules are filtered (S9).
5. Single-user Nix needs a passwd entry for the box user, or SSH to the builder fails (S1).
6. Once the owner approves a PR, the App can merge it through the API. Only the merge guard hook stops that. The merged code is still the code that the owner approved (S10).
7. The pod role needs `get` as well as `create` on `pods/exec` and `pods/attach`, because current `kubectl` uses WebSockets (S7).

## Results

| # | Result | Evidence |
|---|---|---|
| S1 | **Pass.** | A pod in a baseline namespace ran single-user Nix as uid 1000 with `/nix` on a volume. Local builds, cache downloads and sandboxed builds worked: the pod allows user namespaces. With `max-jobs = 0` and an `ssh-ng` builder line, a fresh x86_64 derivation built on the scratch builder and came back to the pod. SSH failed until the box user had a passwd entry. The box image already has one. |
| S2 | **Pass, with two notes.** | A second NetworkPolicy in one namespace opened the builder's port 22 and the staging API port. The other namespace reached neither. Neither reached ame0's ports 22 and 6443, the hypervisor, or other LAN hosts. Note 1: in three of three runs, a new pod's first connection to a LAN host succeeded, within its first second. kube-router applies the policy after the pod starts. Note 2: both namespaces reach the home's public address on 443 (R12 in the design review). |
| S3 | **Pass.** | From a pod, `nix build` of the demo deploy built on the scratch builder in 135 s. The closure is 921 MiB, and the box image archive is 419 MiB. The pod's store held 3.8 GiB afterward. The deploy then loaded the image over SSH with `sudo k3s ctr images import` on the scratch k3s node and applied the bundle in 83 s. Both demo boxes ran. The node user had full sudo, as the design allows. |
| S4 | **Pass, with a timing rule.** | A pod with only an installation token pushed a branch and opened a PR. GitHub shows the App as the author. The owner approved it as user-a. The token came from a Secret that a minter outside the namespace wrote. After the Secret changed, the pod's mounted file changed about two minutes later. Until then, the pod used the old token, so revoking it early broke pushes. `gh` reads `GH_TOKEN` once, so the box needs a `gh` wrapper and a git credential helper that read the file on each call. With both, push and comment worked after the refresh. |
| S5 | **Pass, with a gap.** | A logging hook on `SessionStart` and `SessionEnd` ran in `box-user-a`. Every Remote Control session started in its own worktree and fired `SessionStart` with `session_id` and `transcript_path`. Archiving a session fired `SessionEnd` with reason `other`, and the transcript (29 lines) was still on disk. The transcript also stays after the worktree is removed. Stopping a session only stopped its turn: the process kept running, and no `SessionEnd` fired then. The stopped session and an idle one both ran for 18 hours without a timeout. Both fired `SessionEnd` with reason `other` when they ended at 21:13 UTC on 2026-12-15. |
| S6 | **Pass.** | gitleaks 8.30.1, the version in the pinned nixpkgs, ran in a pod with all egress blocked. It found the planted GitHub classic, fine-grained and App tokens, the Anthropic key, the Slack token and the private key. With a valid AWS key ID, it found that too. It does not find a plain password, which T6 already accepts. |
| S7 | **Pass.** | The thread bound the test role to the owner's OIDC user in a test namespace and tried each action by impersonation. Exec, attach, logs, port-forward and deleting pods worked. Creating or deleting NetworkPolicies, Roles, RoleBindings, ServiceAccounts, Secrets, ConfigMaps and pods was refused. `get`, `list` and `watch` on Secrets were refused. Other namespaces were refused. |
| S8 | **Pass.** | The same pod cloned the private KM scratch repo and pushed a commit after the token refresh, through the credential helper that reads the token file. |
| S9 | **Pass.** | The scratch VM had a per-VM firewall: DROP by default, DNS to the LAN resolvers, nothing else in private ranges, and the internet open. As root in the guest, the test flushed the guest's own rules. The gateway, the hypervisor, ame0, the owner's builder and other LAN hosts stayed unreachable. GitHub and the Nix cache answered. With `ipfilter` on, the host dropped traffic from a second address that root added in the guest. |
| S10 | **Pass.** | Against the scratch repo with the final rules, GitHub refused each of these for the App token: merge before approval, enable auto-merge, push or force-push `main`, and create, move or delete a `v*` tag by push or API. It also refused a push under `.github/workflows/`, a ruleset edit or delete, turning on auto-merge in the settings, and approval of the App's own PR. After the owner's approval, the App merged the PR through the API. |
| S11 | **Pass.** | The hypervisor has 4 cores and 62 GiB of memory, with about 21 GiB available. The thin pool for VM disks has about 180 GiB free. Sizing: ame-stg 2 vCPU and 4 GiB (balloon 2 GiB) with 32 GiB of disk. The box builder 4 vCPU and 6 GiB (balloon 3 GiB) with 60 GiB of disk. Every guest shares the 4 cores, so box builds compete with the owner's builds for CPU, but not for a store. |

## Changes to the design

- **Run record capture (feature 2).** `SessionEnd` fires when a session ends, but stopped and idle sessions stay open for hours. Capture needs a second path for open sessions: a `Stop` hook that updates the run record after each turn, or a sweep of `~/.claude/projects` when the box starts.
- **Token delivery (seed 5).** The minter writes a new token at least 15 minutes before the old one expires and never revokes it. The box image gets a `gh` wrapper and a git credential helper that read the token file on each call.
- **Builder settings (seed 2).** The box's `nix.conf` gets `builders` with the builder's pinned host key, `builders-use-substitutes = true` and `max-jobs = 0`, so nothing builds in the pod by accident. A separate volume for `/nix` keeps the home volume's 20 GiB for work.
- **Node key (seed 1).** The ame-stg node user gets plain sudo, not a rule for one command. cluster-admin is root on that node anyway.
- **Hypervisor firewall (seed 4).** The datacenter firewall is on, with accept-all policies. ame-stg and the box builder each get a VM firewall like the scratch VM's. It drops by default and has `ipfilter` on. It lets in SSH and the API only from ame0, and lets out only DNS to the LAN resolvers and the internet.
- **Pod start race (T3).** Accepted for M1: the box runs nothing that an agent controls in its first second. Revisit if a box ever runs code from the image's entrypoint that an agent can change.
- **Merge after approval (T15).** Accepted for M1. The App can only merge what the owner approved, because a new push dismisses the approval.

## Cleanup

On 2026-12-15 the thread removed the scratch VM and its image, the scratch namespaces and test role on ame0, and the logging hook in `box-user-a`. The datacenter firewall stays on for the seed. The owner removes the test App and the two scratch repos, or keeps them for the seed's App work.
