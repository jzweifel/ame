# DDD-0002: M1 seed and attended dogfooding loop

- Status: M1 exited 2026-12-23, with three gaps carried into M2. See [the close-out](../retros/m1.md#close-out-and-remeasure-dec-23). Design revised 2026-12-14 after M0 and after the design review
- Date: 2026-12-12
- Parent: HLD-0001
- Source: [AME roadmap: building itself after M0](https://claude.ai/artifact/JTtgqoxSrYJ3RazH38cZvN)
- Decisions: PDR-0008, PDR-0010, PDR-0011, ADR-0011, ADR-0012, ADR-0020, ADR-0022 to ADR-0028
- Process: [How we build AME](../process.md), [M0 retrospective](../retros/m0.md)

Scope: M1 makes AME the place where AME is built, with the owner present for every run. The owner builds a small seed with threads on the Mac, as in M0. Agents in AME boxes then build seven features that make later agent work cheaper. Everything runs on the personal plan in subscription mode. Nothing runs unattended.

The seed has six parts:

1. A staging VM, `ame-stg`, that agents deploy to (ADR-0023).
2. Builds from boxes: Nix in the box image, a per-box key for the builder VM, and egress to it. The builder VM itself is live since M0 (ADR-0026).
3. A `team/ame` layer with the `ame-dev` skill and the permissions that agents need.
4. KM v0: one private git repo for the owner's personal circle, at `~/km` in user-a's boxes, a stopgap until the KM service exists (ADR-0022).
5. Owner review on the constitutional paths (ADR-0024), through the AME GitHub App (decision D1, ADR-0027).
6. A narrower role for box owners, so a namespace admin can't re-open box egress (ADR-0028).

Agents then build these features, in this order:

1. A staging smoke test.
2. Run record capture, with pass-1 secret redaction.
3. The `/handoff` and `/resume` skills.
4. A handoff verdict log.
5. A trailer lint Action that comments and never blocks.
6. Friction capture as GitHub issues.
7. A charter generator.

M1 is done when every item in [Definition of done](#definition-of-done) is ticked. The "Exit measurement" table under APIs says how each exit criterion is measured.

## Changes after M0

M0 changed several facts that the first draft of this design assumed. This revision applies them.

| Change in M0 | Effect on M1 |
|---|---|
| Each identity owns a repo (PDR-0011 amendment). user-a boxes work on `ame`, user-b boxes on `<homelab-repo>`. They ask each other for cross-repo changes. | M1 threads that change AME run on `box-user-a`. A change to `<homelab-repo>`, such as a layer, goes to a `box-user-b` thread as a request. The cross-approval risk between the two identities is closed. |
| A managed merge guard hook refuses merge, approve, review, ruleset and push-to-`main` commands in boxes. | The `team/ame` layer no longer needs its own deny rules for these. The hook matches command text, so it stays a guardrail. |
| The owner reviews `ame` as user-a, the PR author, so a required code owner review can't pass (ADR-0024 note). | The first draft's branch protection can't work. Decision D1 picks a replacement. |
| A namespace admin can add a NetworkPolicy that re-opens box egress. | A narrower role replaces `admin` (seed part 6, ADR-0028). |
| Each box's NetworkPolicy blocks private ranges, including the builder VM and other LAN hosts. | Boxes that build or deploy need egress rules for the builder and ame-stg, and nothing else. The seed replaces the global `extraBoxEgress` with each identity's `egress`. |
| Boxes reach the tailnet through a Tailscale sidecar until headscale 0.30 ships (ADR-0020 amendment). Tailnet auth keys are made at deploy time. | Staging boxes don't join the tailnet: they hold fake identities. The `staging` profile turns the sidecar off. |
| The OIDC provider's user name can differ from the GitHub login (`oidcUser`). | No change for staging, which has OIDC off. |
| The deploy loads the box image over SSH with `sudo k3s ctr images import` on the node. The box image has no Nix. | An agent that deploys to ame-stg needs Nix in the box and an SSH path to the ame-stg node. Spikes S1 and S3 test this. |
| The builder VM exists, and VM tests take 5 to 10 minutes there. | Seed part 2 is smaller. |

## Decisions

The owner decides these before the build starts. Each one has a recommendation and, once made, the owner's choice.

| # | Question | Options | Recommendation | Decided |
|---|---|---|---|---|
| D1 | How does the owner review constitutional paths, when the owner and the PR author are the same account? | **A.** Agents push and open PRs through an AME GitHub App with no admin rights. The owner reviews as user-a, which the App is not (ADR-0027). **B.** A third GitHub account that only the owner uses, named as code owner. **C.** No required review in M1. The merge guard hook and owner-only merges stay the only controls. | **A.** It also takes the admin token out of the boxes, which closes the "edit the ruleset" path from the M0 review. It costs one App, a token sidecar and spike S4. If S4 fails, fall back to C for M1 and keep A for M2. | **A** (owner, 2026-12-14) |
| D2 | Where do boxes build? The builder VM also builds every x86_64-linux closure the owner deploys to ame0, and a trusted Nix user there can plant any store path (T11). | **A.** A second builder VM only for boxes. The owner's builds never use it. **B.** Boxes build on ame-stg, which is already untrusted and disposable. It needs KVM for VM tests. **C.** Keep one builder, and make boxes untrusted Nix users. Remote builds then need signed inputs, which needs its own spike. | **A.** It keeps ame-stg simple and separates the owner's builds from agent builds completely. Spike S11 checks that the hypervisor has room. If not, B. | **A** (owner, 2026-12-14) |
| D3 | How do boxes write to `<homelab-repo>` in M1? It is private on a free plan, so GitHub offers no branch protection, and a merge to `main` deploys hosts (T12). | **A.** Upgrade the user-b account to a paid plan, then protect `main` as in D1 and install the App there. **B.** No box writes to `<homelab-repo>` in M1. `box-user-b` logs out of `gh`, and homelab changes come from threads on the Mac, as in M0. **C.** Keep today's state. | **B** for the seed, then **A** before a box works on homelab. The M1 build plan already does homelab work on the Mac. C leaves a path from a box to production. | **B** (owner, 2026-12-14). No paid plan for now, so B holds until the repo moves somewhere that can protect `main`. |
| D4 | Where does KM v0 live, given that each App installation reaches only its own account's repos? | **A.** One KM repo for each identity. **B.** One KM repo for each circle (ADR-0009, ADR-0022). M1 has one circle, the owner's personal circle, so one repo in user-a's account, inside user-a's App installation. **C.** One shared repo with a deploy key in each box. | **B.** Knowledge is scoped by circle, not by identity, as in a company. Under D3, `box-user-b` runs nothing in M1, so it needs no KM access yet. Later, circle repos move to one organization with one App installation. | **B** (owner, 2026-12-14) |

## Assumptions and spikes

Each row is an environment assumption that the design depends on. Before the build starts, one thread tests each assumption in an hour or less, and records the result here. If a spike fails, the design changes before any build step starts. The spikes ran on 2026-12-14 and 2026-12-15. [The spike record](../reviews/m1-spikes.md) has the evidence and the changes that the results make to this design.

| # | Assumption | Spike | Blocks | Result |
|---|---|---|---|---|
| S1 | Nix runs in an unprivileged box pod under Pod Security baseline, as single-user Nix with its store on a volume, and sends builds to the builder VM. | Run single-user Nix in a test pod on ame0. Build a small x86_64 derivation through the builder. | Seed 2 | Pass (2026-12-15). Needs a passwd entry for the box user and `max-jobs = 0`. See [spikes](../reviews/m1-spikes.md). |
| S2 | Egress rules for one identity can open the builder's port 22 and ame-stg's ports 22 and 6443, and nothing else in private ranges. Another identity's box gets none of them. | Add the rules for a test namespace on ame0. From it and from a second namespace, probe the builder, ame-stg, ame0, one other LAN host, and the home's public address. | Seed 1, 2 | Pass (2026-12-15). A new pod reaches the LAN for up to a second before the policy applies. See [spikes](../reviews/m1-spikes.md). |
| S3 | A box can deploy to ame-stg: build the image on the builder, copy it to the box (the home volume is 20 GiB), and load it on the node over SSH. cluster-admin on ame-stg is root on its node anyway, so the node key needs no sudo limit. | Run the deploy from a test pod on a scratch k3s VM. | Seed 1, feature 1 | Pass (2026-12-15). Build 135 s, image 419 MiB, deploy 83 s. See [spikes](../reviews/m1-spikes.md). |
| S4 | With a GitHub App installation token that a sidecar refreshes each hour, `gh`, `git push` and Claude Code's PR flow work in a box. The PR shows the App as author, and the owner can approve it as user-a. A token minter outside the box namespace serves each box a token for its own repos only. | Make a test App on a scratch repo. Run a PR flow with a token file, across one refresh. Note: with "approve the latest push", the owner can't approve a fixup that the owner pushed. | Seed 5, if D1 is A | Pass (2026-12-15). A refreshed token reaches the pod about two minutes after the Secret changes. See [spikes](../reviews/m1-spikes.md). |
| S5 | The `SessionEnd` hook fires for Remote Control sessions in worktree mode, with `session_id` and `transcript_path`, also when the session times out. | Add a logging hook to one box. End sessions in each way. | Feature 2 | Pass, with a gap (2026-12-15). Fires when a session ends. Stopped and idle sessions stay open for at least 18 hours. See [spikes](../reviews/m1-spikes.md). |
| S6 | `gitleaks` runs offline in the box and catches test secrets in a transcript. | Run it on a sample transcript that holds planted secrets. | Feature 2 | Pass (2026-12-15). Misses plain passwords, as T6 expects. See [spikes](../reviews/m1-spikes.md). |
| S7 | A custom role lets the owner exec, attach to tmux, read logs and delete pods, but refuses NetworkPolicy, Role and RoleBinding writes, and any read of Secrets. | Bind the role to the owner's OIDC user in a test namespace. Try each action. | Seed 6 | Pass (2026-12-15). Exec and attach need `get` and `create`. See [spikes](../reviews/m1-spikes.md). |
| S8 | A user-a box can clone, commit and push the KM repo with the App token, also from the `SessionEnd` hook after the session's token file has rotated. | Push from a test pod with a token file, then again after a refresh. | Seed 4, feature 2 | Pass (2026-12-15). See [spikes](../reviews/m1-spikes.md). |
| S9 | The hypervisor's per-VM firewall filters the builder's and ame-stg's traffic, and root in the guest can't change it. | Turn on the firewall for a scratch VM. As root in it, flush the guest's own rules and probe the LAN. | Seed 1, 2 | Pass (2026-12-15). Needs the datacenter firewall on, now on with accept-all policies. See [spikes](../reviews/m1-spikes.md). |
| S10 | With only the App token, a box can't push to `main`, create or move a `v*` tag, enable auto-merge, merge before the owner's approval, push under `.github/workflows/`, or edit a ruleset. | Try each one from a test pod against the scratch repo from S4, with the final rules. | Seed 5 | Pass (2026-12-15). After the owner's approval, the App can merge through the API. See [spikes](../reviews/m1-spikes.md). |
| S11 | The hypervisor has room for ame-stg and, with D2 option A, a second builder, next to ame0 and the existing builder. | Read the hypervisor's free memory, CPU and disk. Size both VMs. | Seed 1, 2 | Pass (2026-12-15). About 21 GiB free. ame-stg 2 vCPU, 4 GiB. Box builder 4 vCPU, 6 GiB. See [spikes](../reviews/m1-spikes.md). |

## Threat model

The question for each part of M1 is: how could a box abuse this? The actors are an agent that goes wrong (bad judgment, or a prompt injection from an issue, a PR comment or a web page), and a person who holds a stolen OIDC kubeconfig. M1 is attended, so the owner sees every run. The controls below must still hold when the owner misses something.

| # | Threat | Path | Control | What is left |
|---|---|---|---|---|
| T1 | An agent merges its own PR or weakens branch rules. | The box's `gh` login owns the repo, with admin rights. | Merge guard hook. With D1 option A, the App token has no admin or bypass rights, and a required owner review gates merges. | Until D1 lands, only the hook, which matches command text. |
| T2 | An agent deploys to ame0. | `kubectl` or `ssh` from the box. | The box holds no ame0 credentials. NetworkPolicy blocks ame0's ports 22 and 6443. | Low. |
| T3 | An agent pivots from the builder or ame-stg to the LAN. | The builder's trusted user is root-equivalent on the builder. cluster-admin on ame-stg is root on its node. | Both VMs hold no secrets. The hypervisor's per-VM firewall, outside the guest, allows only what each VM needs: GitHub, the Nix caches and nothing else on the LAN. A firewall inside the guest doesn't count, because the agent is root there. | Medium until spikes S2 and S9 pass. |
| T4 | An agent loosens a constitutional path, such as a hook, a layer or a decision record. | A PR that the owner merges without noticing. | The owner reviews every PR. With D1 option A, CODEOWNERS makes that review required on these paths. | With option C, only the owner's attention. |
| T5 | An agent widens its own permissions through the `team/ame` layer. | The layer lives in `<homelab-repo>`, so a user-a box must ask a user-b box to change it. | `layers/` is a constitutional path in `<homelab-repo>`. The owner reviews the user-b PR. A request from another box is never the owner's approval. | Request laundering through the other box, caught only by review. GitHub can't enforce review on `<homelab-repo>` until D3 option A (T12). |
| T6 | Secrets leak into KM through transcripts. | A secret printed in a session. | Pass-1 redaction. If redaction fails, the run record keeps only metadata. An at-rest scan is an exit criterion. | Secrets that neither the exact match nor gitleaks know. |
| T7 | A stolen OIDC kubeconfig re-opens box egress or runs a privileged pod. | Namespace `admin` role. | Pod Security baseline (M0). The narrower role refuses NetworkPolicy and RBAC writes (ADR-0028). | Low. |
| T8 | An agent sends data out over the internet. | Boxes have open internet egress. | Attended runs. Short-lived App tokens with D1 option A. No ame0 or LAN secrets in the box. | Accepted for M1. Egress allow lists can come later. |
| T9 | An agent changes a charter's goal or another run's KM files. | `~/km` is a plain git repo. | Only the owner approves a charter. Each run writes only its own files. | A rule, not enforcement, until the KM service exists. |
| T10 | An agent damages ame-stg. | cluster-admin on ame-stg. | ame-stg holds nothing real. Anyone can rebuild it from `main`. | Expected. |
| T11 | An agent plants code in the owner's next ame0 deploy. | A trusted Nix user on a builder can import any content under any store path name. The owner's Mac asks the same builder for ame0's system closure, gets the planted path, and deploys it. | D2: boxes never share a builder with the owner's builds. | Low after D2. Critical before it. |
| T12 | An agent deploys homelab hosts, or changes ame0's config, through `<homelab-repo>`. | That repo has no branch protection, and a merge to `main` deploys several hosts. `box-user-b` holds user-b's `gh` token with admin rights. Its pull requests run CI on a self-hosted runner on the LAN. | D3. Until D3 is done, `box-user-b` holds no GitHub write token. | Exists since M0. Critical until D3. |
| T13 | An agent uses the identity's old admin token after the App lands. | The `gh` OAuth token stays in `~/.config/gh/hosts.yml` on the home volume. | A seed step logs out of `gh` in each box and deletes the file. A DoD check proves it. | Low after the step. |
| T14 | A stolen OIDC kubeconfig takes the App's private key. | Exec into the token sidecar, or read its Secret. One key mints tokens for both identities. | The minter runs outside the box namespaces (ADR-0027 note). The box namespace holds only short-lived tokens for its own repos. The owner role reads no Secrets (ADR-0028 note). | Low. |
| T15 | An agent ships code to ame0 without the owner's approval of that code. | The App enables auto-merge, merges through the API, or moves a tag. Or the owner bumps the homelab input to a commit that an agent named: GitHub serves an archive for any commit, also from an unmerged branch. | Auto-merge off. A tag ruleset for `v*` without the App. The owner bumps the input only to a commit on `main`. Spike S10 tests each path. | Low. |
| T16 | An injected instruction persists in KM and steers the next run. | `/resume` reads past run records, which hold transcripts that can quote issues, PRs and web pages. | `/resume` treats run records and handoff notes as data. Only the charter's `goal` and `constraints`, which the owner approved, direct the run. | Medium. A rule in a skill, not enforcement. |
| T17 | A stolen OIDC kubeconfig reaches the tailnet and the LAN behind it. | Exec or attach into the Tailscale sidecar, then use its tailscaled: it is a tailnet node, and the NetworkPolicy doesn't filter its tunnel. The tailnet had no access policy, so the node reached every other node and the subnet routes. | An admission policy limits exec and attach in box namespaces to the `box` container (ADR-0028 note, 2026-12-18). In `<homelab-repo>`, the tailnet's policy tags boxes `tag:ame-box`: people reach a box on port 22, and a box opens no connections. | Low after both. Found by a read-only check on ame0 on 2026-12-18. |

A separate thread reviewed this design on 2026-12-14 and added T11 to T16. See [the M1 design review](../reviews/m1-design.md).

## Definition of done

The coordinator ticks an item when the PR or record that proves it merges, and links it.

**Before the build**

- [x] The owner decides D1: option A, the AME GitHub App.
- [x] An adversarial review of this design is done, and its findings are in the threat model. [#18](https://github.com/jzweifel/ame/pull/18), 2026-12-14.
- [x] The owner decides D2 (A), D3 (B) and D4 (B).
- [x] Spikes S1 to S11 have results, and the design reflects them. See [the spike record](../reviews/m1-spikes.md).

**Seed**

- [x] ame-stg runs the `ame-host` module with the `staging` profile. Live 2026-12-17; the smoke test passes there from `main`.
- [x] A box builds through the builder VM and deploys to ame-stg. First box run, [#29](https://github.com/jzweifel/ame/pull/29), 2026-12-18.
- [x] The `team/ame` layer is live on user-a's boxes. Since the seed deploy on 2026-12-18.
- [x] KM v0 is cloned at `~/km` in user-a's boxes. See [the DDD-0003 checks](../spikes/ddd-0003-dod-checks.md#other-dod-items).
- [x] Owner review works as D1 says: spike S10's negative tests pass against the live rules on the `ame` repo. 2026-12-22, see [the seed checks](../retros/m1.md#seed-checks). Moving or deleting a `v*` tag is untested, because the repo has no tags.
- [x] No box holds a `gh` OAuth token: `gh auth status` without the App token fails in each box, and no `hosts.yml` is on a home volume. 2026-12-22, see [the seed checks](../retros/m1.md#seed-checks).
- [x] D3 holds: `box-user-b` can't push to `<homelab-repo>`, or `main` there is protected. 2026-12-22, see [the seed checks](../retros/m1.md#seed-checks).
- [x] The owner's OIDC user can't read Secrets in a box namespace, and the App key is in no box namespace. 2026-12-22, see [the seed checks](../retros/m1.md#seed-checks).
- [x] ame0's API server writes an audit log. 2026-12-22, see [the seed checks](../retros/m1.md#seed-checks).
- [x] The narrower box owner role replaces `admin` on ame0. [#20](https://github.com/jzweifel/ame/pull/20); a read-only check on ame0 on 2026-12-18 found the old admin bindings gone.
- [x] An end-to-end run from `box-user-a` goes from a change to a smoke test on ame-stg to a draft PR. [#29](https://github.com/jzweifel/ame/pull/29), 2026-12-18.

**Features**

- [x] 1. Staging smoke test. [#29](https://github.com/jzweifel/ame/pull/29)
- [x] 2. Run record capture with pass-1 redaction. [#36](https://github.com/jzweifel/ame/pull/36)
- [x] 3. `/handoff` and `/resume`. [#39](https://github.com/jzweifel/ame/pull/39)
- [x] 4. Handoff verdict log. [#41](https://github.com/jzweifel/ame/pull/41)
- [x] 5. Trailer lint Action. [#43](https://github.com/jzweifel/ame/pull/43), fixed to run in [#51](https://github.com/jzweifel/ame/pull/51)
- [x] 6. Friction issues. [#46](https://github.com/jzweifel/ame/pull/46)
- [x] 7. Charter generator. [#48](https://github.com/jzweifel/ame/pull/48)

**Exit criteria** (see Exit measurement). Measured on 2026-12-20 in [the M1 retro](../retros/m1.md#exit-measurement): the open items below did not pass. The owner exited M1 on 2026-12-23 after [a remeasure](../retros/m1.md#close-out-and-remeasure-dec-23) and carries three gaps into M2: 20 handoffs with verdicts, one staging catch, and the 70% two-week share. Items that did not fully pass stay unticked.

- [ ] At least 10 merged PRs, and at least 70% of merges over the last two weeks, come from AME runs with valid trailers.
- [ ] Each of those PRs links to a run record, and the owner gets from a PR to its transcript in under a minute.
- [ ] Agents deployed every change to ame-stg, and none touched ame0.
- [ ] At least 20 handoffs went through `/handoff`, each with a logged verdict.
- [ ] One bad change was caught on staging, and one ame0 rollback to the previous tag was rehearsed.
- [x] A manual at-rest scan of KM finds no secrets. 2026-12-20, see [the M1 retro](../retros/m1.md#exit-measurement).
- [ ] The owner records review time per PR.
- [x] The M1 retro is written, and the process document is up to date. [M1 retro](../retros/m1.md), 2026-12-20.

## Build plan

Each phase starts when the one before it is done. Within a phase, independent threads run at the same time. PRs that depend on each other open as a stack, so the owner reviews and merges a stack in one sitting.

1. **Design review.** A thread reviews this design adversarially. The owner decides D1.
2. **Spikes.** One thread for each spike, on the Mac. Each thread records its result in this design.
3. **Seed, `ame` stack** (threads on the Mac): Nix and builder settings in the box image, the `staging` profile without the tailnet, per-identity egress and credentials, the narrower role, and the App token minter if D1 is A.
4. **Seed, `<homelab-repo>` stack** (threads on the Mac). The first deploy after the `ame` stack also deletes each box's old `box-<login>-admin` RoleBinding, because a deploy only adds and updates objects: the ame-stg VM and the builder for boxes (D2) behind the hypervisor's firewall, builder keys and egress rules, the API audit log on ame0, the `team/ame` layer, the GitHub App and branch rules, then the `ame` input bump and deploy. The owner logs out of `gh` in each box and creates the KM repo in user-a's account (D4).
5. **Seed check.** An end-to-end run from `box-user-a`, then an adversarial review of the live seed.
6. **Features 1 to 7,** built by agents in boxes, in order.
7. **Exit.** Measure, demo, and write the M1 retro.

## Data Model

### Hosts and clusters

| Host | Role | Who deploys to it | Identities |
|---|---|---|---|
| ame0 | Runs the real boxes for user-a (owns `ame`) and user-b (owns `<homelab-repo>`) | The owner, by rebuilding `<homelab-repo>` at a pinned `ame` tag | user-a, user-b |
| ame-stg | Runs the same `ame-host` module with a `staging` profile | Agents, with `nix run .#deploy-staging` | Fake: `stg-a`, `stg-b` |
| Builder VM | Runs `nix flake check` and NixOS VM tests for boxes | Nobody: boxes send builds to it over SSH | None |

All three hosts are NixOS VMs on the hypervisor, defined in `<homelab-repo>`. ame-stg holds no real logins, secrets or data. It can be wiped and rebuilt at any time.

The `staging` profile differs from `homelab` in three ways:

- It uses the fake identities `stg-a` and `stg-b` from `examples/staging`, with no SSH keys.
- Its boxes skip Remote Control, because nothing signs in to Claude on staging.
- Its boxes skip the Tailscale sidecar, because fake identities must not join the owner's tailnet. Agents reach staging boxes with `kubectl exec`.
- Its OIDC flags are off, so the deploy uses a cluster-admin kubeconfig for ame-stg.

### Box credentials for M1

| Credential | Where it lives in the box | Scope | Source |
|---|---|---|---|
| Kubeconfig | `/run/ame/credentials/kubeconfig`, one context named `ame-stg`. The box sets `KUBECONFIG` to it | cluster-admin on ame-stg only | The `box-credentials` Secret, from a sops file in `<homelab-repo>`, mounted read-only |
| Builder key | `/run/ame/credentials/builder-key`, Ed25519, named in the identity's `nixBuilders` | Login as `nix-remote` on the builder VM only | The `box-credentials` Secret, one key per box |
| ame-stg node key | `/run/ame/credentials/ame-stg-key`, Ed25519, named by the `ame-stg` host in the identity's `sshConfig` | Login on the ame-stg node with sudo. cluster-admin is root on that node anyway (spike S3) | The `box-credentials` Secret, one key per box |
| GitHub, D1 option A | `/run/ame/github/token`, from the `github-token` Secret that the minter rewrites every 30 minutes, without revoking the old token. A `gh` wrapper and a git credential helper read the file on each call (spike S4) | The AME GitHub App's installation on the identity's account: contents, pull requests and issues, no administration | A minter outside the box namespaces holds the App's private key. The box namespace sees only a token for its own repos (ADR-0027 note) |
| GitHub, otherwise | None. The box deletes `~/.config/gh/hosts.yml` on every start (T13) | None | None |
| Claude | `claude auth login`, typed by the owner (M0) | The personal plan | Never in sops |

The kubeconfig has no context for ame0, and nothing in the box can create one, because the box has no ame0 credentials. Only user-a's boxes get these credentials and the egress rules for the builder and ame-stg. user-b's boxes keep the M0 policy. In M0 code, `extraBoxEgress` applied to every box and both identities include the `ame` team layer, so the seed keys egress and credentials by identity: the identity options `egress`, `nixBuilders`, `sshConfig`, `sshKnownHosts`, `github` and `kmRepo`. The staging identities have no SSH keys, because agents reach staging boxes with `kubectl exec`, so no test key exists to leak into the `homelab` profile. The builder key is a classical signature key, which ADR-0013 allows as a tracked exception. The builder's sshd offers only ML-KEM key exchange, the same as ame0.

### The `team/ame` layer

The layer lives in `<homelab-repo>` at `layers/team/ame.nix`. user-a's stack includes it, because user-a's boxes own the `ame` repo.

| Option | M1 value |
|---|---|
| `instructions` | Points agents to the repo's own `CLAUDE.md` and to `~/km/charters/` |
| `skills` | `ame-dev`, `handoff`, `resume`, shipped from `skills/` in the `ame` repo |
| `permissions.allow` | `nix` (build, flake check, run), `kubectl --context ame-stg`, `gh` (issue, pr create, pr view) |
| `permissions.deny` | `kubectl` without `--context ame-stg`. The company layer's merge guard hook already refuses merge, review, ruleset and push-to-`main` commands |
| `packages` | `gitleaks`, `kubectl`, `yq` |
| Nix settings | None in the layer. The identity's `nixBuilders` sets `builders`, `builders-use-substitutes = true` and `max-jobs = 0` in the box's `nix.conf` |

In-box rules are advisory (ADR-0007). The real guards are that the box holds no ame0 credentials, the NetworkPolicy, and the owner's review as D1 decides.

### KM v0 layout

KM v0 is one private git repo for the personal circle, in user-a's account, cloned at `~/km` in user-a's boxes (D4). [DDD-0003](ddd-0003-km-seed-and-km-optional-boxes.md) adds the seed content, how boxes write to `~/km`, and local KM for boxes with no KM repo. Each folder maps to one document collection in the future KM service. Frontmatter maps to document metadata. Nobody edits a file in another run's folder.

```text
~/km/
  charters/<charter-id>.md
  handoffs/<charter-id>/<seq>-<run-id>.md
  handoffs/<charter-id>/<seq>-<run-id>.verdict-<resume-run-id>.yaml
  runs/<run-id>.md
  reports/<charter-id>/<date>-<run-id>.md
  templates/charter.md
  templates/handoff.md
```

A `<charter-id>` is `<issue-number>-<slug>`, for example `42-staging-smoke-test`. A `<run-id>` is the Claude Code session id, the same value as the `AME-Run` trailer (ADR-0008).

### Charter

| Field | Meaning |
|---|---|
| `id` | The charter id |
| `issue` | The GitHub issue it comes from, as `<owner>/<repo>#<n>` |
| `goal` | One or two sentences that say what done looks like |
| `constraints` | What the agent must not do or change |
| `decisions` | Decisions made so far, each with its date and who made it |
| `open_questions` | Questions that block or shape the work |
| `phase` | Current phase, for example `design`, `build` or `verify` |
| `model` | Model for the current phase, limited by `allowedModels` in the layers |
| `status` | `draft`, `approved`, `active`, `done` or `dropped` |

The coordinator writes a charter as `draft`. Only the owner moves it to `approved`. Agents may append to `decisions` and `open_questions`, but they don't change `goal` or `constraints`.

### Handoff note and verdict

| Field | Meaning |
|---|---|
| `charter` | The charter id |
| `seq` | Handoff number within the charter, starting at 1 |
| `from_run` | The run id of the session that is ending |
| `reason` | `context` (context ran long), `phase` (phase changed) or `model` (model switch, which is always a recycle) |
| `state` | What is done, with commits and PR links |
| `next_move` | The first thing the fresh session will do |
| `open_questions` | Anything the fresh session must ask before it acts |
| `friction` | Items that slowed the session down, one line each |

The verdict file sits beside its handoff note. Its name holds both run ids: `<seq>-<run-id>.verdict-<resume-run-id>.yaml`, where `<run-id>` wrote the handoff and `<resume-run-id>` is the fresh session that records the verdict. Every KM file name then holds the run id of the run that writes it ([DDD-0003](ddd-0003-km-seed-and-km-optional-boxes.md) K5):

| Field | Meaning |
|---|---|
| `verdict` | `approve` or `reject` |
| `gaps` | What the fresh session missed or got wrong, one item each, or empty on a clean approve |
| `to_run` | The run id of the fresh session that stated its first move |
| `decided_by` | Always the owner in M1 |
| `recorded_by` | The run id of the session that wrote this file |
| `at` | Timestamp |

The verdict log is the labeled data for the M2 shadow judge, so a reject must name at least one gap.

### Run record

`~/km/runs/<run-id>.md` holds YAML frontmatter and a body.

| Field | Meaning |
|---|---|
| `run_id` | The Claude Code session id |
| `identity` | `user-a` or `user-b` |
| `box` | `box-<login>` |
| `charter` | The charter id, or empty for an ad hoc session |
| `stack` | The `AME-Stack` hash |
| `model` | The model or models used |
| `started`, `ended` | Timestamps |
| `end_reason` | The reason from the `SessionEnd` hook, or `open` while the session runs. A stopped session stays open and fires no `SessionEnd` (spike S5), so a `Stop` hook updates the record after each turn |
| `commits` | Commit SHAs made in the session, with their trailers |
| `prs` | PR URLs opened or updated in the session |
| `smoke` | The last smoke test result, if any |
| `redaction` | `ok` with counts per rule, or `failed` |

The body is the redacted transcript, rendered as Markdown. The raw transcript stays only on the box PVC under `~/.claude/projects`.

### Constitutional paths

The owner reviews every PR in M1, so the `ame` repo's `.github/CODEOWNERS` names the owner for `*`. The table below says why the paths matter most. It is not the scope of the review: files such as `lib/mk-ame.nix` (NetworkPolicy, RBAC, Pod Security), `lib/box-image.nix`, `lib/claude-code.nix`, `flake.lock`, `CLAUDE.md` and the skills hold guards too. With D1 option A, the ruleset on `main` requires one code owner review, approval of the most recent push, and dismissal of stale reviews, and the App has no bypass. Auto-merge is off. A second ruleset lets only the owner create, move or delete `v*` tags.

| Path | Why it is constitutional |
|---|---|
| `.github/CODEOWNERS`, `.github/workflows/` | Changing them changes who reviews and what runs on PRs |
| `lib/run-trailers.nix`, `lib/merge-guard.nix`, and the run capture hook when it lands | The provenance hooks and the merge guard |
| `modules/ame-host.nix` | Host security settings: PQ key exchange, secrets encryption, OIDC |
| `layers/company/`, `layers/org/` | Upper layers, if example or default layers ship in this repo |
| `docs/adr/`, `docs/pdr/` | Decision records |
| `.sops.yaml` | Secrets recipients and rules |

The upper layers and secrets of a deployment live in `<homelab-repo>`. GitHub enforces CODEOWNERS there only after D3 option A.

## APIs

| Interface | Shape |
|---|---|
| `nix run .#deploy-staging` | Same deploy command as M0, for the fake identities in `examples/staging` and the `staging` profile, which turns off Remote Control, the tailnet and OIDC. It loads the image over the `ame-stg` ssh host and applies with the `ame-stg` context |
| `nix run .#smoke -- --context ame-stg [--identity stg-a]` | Deploys, waits for the box pod to be Ready (timeout 300 s), runs `claude --version` in it, and checks that `/etc/claude-code/managed-settings.json` matches the rendered layers. Prints one JSON line and exits 0 on pass, 1 on deploy failure, 2 on timeout, 3 on a wrong Claude Code version, 4 on a layer mismatch |
| `ame-dev` skill | Steps for an AME change: read the charter, build, run `nix flake check` on the builder, deploy to ame-stg, run the smoke test, open a draft PR |
| `SessionEnd` hook `ame-run-capture` | Reads the hook JSON on stdin (`session_id`, `transcript_path`, `reason`). Redacts, then writes `~/km/runs/<run-id>.md`, commits it to the KM repo and pushes |
| Redaction pass 1 | First, exact-match replacement of every value from AME-mounted secret files, listed in `/etc/ame/redact-sources`. Then `gitleaks detect --no-git` on the result. Each match becomes `[REDACTED:<rule>]` |
| `/handoff` skill | Writes the handoff note against the charter, files friction issues, writes a stage report, then tells the owner to end the session |
| `/resume <charter-id>` skill | Reads the charter, the latest handoff note and the last three run records. States its understanding and first move, then waits. Once the owner answers, it writes the verdict file |
| Trailer lint | GitHub Action on `pull_request`. Checks each commit for `Co-Authored-By`, `AME-Run: <uuid>` and `AME-Stack: <hash>`. Checks the PR body for a `Run record:` line. Posts or updates one comment, and always exits 0 |
| Friction issues | `gh issue create --label friction`, with a title, the run id and the charter id. The `/handoff` skill and the end of the session both use it |
| Charter generator | The coordinator starts a thread on a box. The thread runs `ame-charter new --issue <n>`, which copies `templates/charter.md` to `charters/<id>.md`. It fills the fields from the issue and the project chat, and commits the charter as `draft` |
| `/review-time <minutes>` | A PR comment by the owner that records review time for the M2 baseline |
| `nix run .#metrics -- --since 14d` | Reads merged PRs through `gh api` and prints the exit measurements below |

### Exit measurement

| Roadmap exit criterion | How it is measured |
|---|---|
| At least 10 merged PRs, and at least 70% of merges over the last two weeks, come from AME runs with valid trailers | `metrics` counts merged PRs whose commits all pass the trailer lint rules |
| Each of those PRs links to a run record, and the owner can get from a PR to its transcript in under a minute | The trailer lint checks the `Run record:` line. The owner times a sample of five PRs |
| Agents deployed every change to ame-stg, and none touched ame0 | Each run record has a passing `smoke` result. The ame0 API server audit log (turned on in the seed) shows no requests from box service accounts or box IPs. Each ame0 deploy in the period built its closure without the boxes' builder |
| At least 20 handoffs went through `/handoff`, each with a logged verdict | `metrics` counts the verdict files in `~/km/handoffs/` |
| One bad change was caught on staging, and one ame0 rollback to the previous tag was rehearsed | The owner records both in a stage report under `reports/m1/` |
| A manual at-rest scan of KM finds no secrets | `gitleaks detect` over the whole `~/km` history |
| The owner records review time per PR | `metrics` reads the `/review-time` comments |

## Sequence Diagrams

**The M1 dogfooding loop**

```mermaid
sequenceDiagram
  participant O as Owner
  participant C as Coordinator (Claude project)
  participant T as Thread on box-user-a
  participant B as Builder VM
  participant S as ame-stg
  participant G as GitHub
  O->>C: pick issue #n
  C->>T: start thread (Remote Control, own worktree)
  T->>T: ame-charter new, commit draft to ~/km
  O->>C: approve charter
  T->>T: read charter and ame-dev skill, write code
  T->>B: nix flake check (remote build)
  B-->>T: pass
  T->>S: nix run .#deploy-staging
  T->>S: nix run .#smoke
  S-->>T: exit 0
  T->>G: push branch, open draft PR with trailers and run record link
  G->>G: CI and trailer lint comment
  O->>G: review from the run record, merge
  Note over T: SessionEnd hook writes ~/km/runs/<run-id>.md
  T->>G: friction issues (label friction)
```

**Handoff and resume**

```mermaid
sequenceDiagram
  participant O as Owner
  participant A as Old session
  participant K as ~/km
  participant N as Fresh session
  A->>K: /handoff writes handoffs/<id>/<seq>-<run>.md
  A->>K: stage report and friction issues
  O->>A: end session
  O->>N: start thread with /resume <charter-id>
  N->>K: read charter, handoff, last 3 runs
  N-->>O: understanding and first move, then wait
  alt approve
    O->>N: approve
    N->>K: verdict approve
    N->>N: continue
  else reject
    O->>N: reject, with gaps
    N->>K: verdict reject, gaps
    N->>A: owner reopens old session or fixes the handoff note
  end
```

**Run capture with redaction**

```mermaid
sequenceDiagram
  participant CC as Claude Code
  participant H as ame-run-capture
  participant R as Redactor
  participant K as ~/km
  CC->>H: SessionEnd (session_id, transcript_path, reason)
  H->>R: transcript
  R->>R: exact-match AME secrets, then gitleaks
  alt redaction ok
    R-->>H: redacted text, counts per rule
    H->>K: write runs/<run-id>.md, commit, push
  else redaction failed
    R-->>H: error
    H->>K: write metadata only, redaction failed
  end
```

**Promote to ame0 and roll back**

```mermaid
sequenceDiagram
  participant O as Owner
  participant G as GitHub (ame repo)
  participant L as homelab repo
  participant V as ame0
  O->>G: merge PR, tag vX.Y.Z
  O->>L: bump ame input to the tagged commit on main
  O->>V: nixos-rebuild switch, then deploy
  alt ame0 broken
    O->>L: revert the input to the previous tag
    O->>V: nixos-rebuild switch, then deploy
  end
```

## Error Handling

| Failure | Handling |
|---|---|
| An agent tries to deploy to ame0 | The box has no ame0 context or credentials, so `kubectl` fails. The deny rule also stops the attempt in-box |
| An agent tries to approve or merge a PR | The merge guard hook stops it in-box. With D1 option A, the App token can't bypass the required owner review. The owner merges only from outside the boxes |
| ame-stg is broken by an agent's change | This is the expected case. The smoke test fails, the PR stays draft, and the owner or the agent rebuilds ame-stg from `main` |
| ame-stg drifts from ame0 | Both import the same `ame-host` module. Only the profile differs. The rollback rehearsal checks that the hosts still match |
| The builder is offline | `nix flake check` falls back to evaluation only. The agent says so in the PR, and the PR can't leave draft until a full check passes |
| The smoke test times out | Exit code 2. The agent attaches `kubectl describe` output for the box pod to the run record and stops for the owner |
| `gitleaks` is missing or fails | The run record keeps only its metadata, with `redaction: failed`. The transcript is never written unredacted |
| The KM push fails, for example because of a conflict | Each run writes only its own files, so a rebase and retry is enough. After three failures the record stays committed locally and is flagged in the next session |
| A session ends without `/handoff`, for example by a crash or by Remote Control timing out | The run record still exists. `/resume` falls back to the charter and the last run records, and says that no handoff note was found |
| The owner rejects a handoff | The fresh session doesn't retry silently (PDR-0008). The owner reopens the old session or edits the handoff note. Then `/resume` runs again |
| A PR has missing or malformed trailers | Trailer lint posts a comment. It never blocks in M1. The PR doesn't count toward the 70% gate |
| Plan usage is near its limit | Concurrent attended threads stay at three or fewer. The owner watches `/status`. Heavy work waits for API mode in M3 |
| A charter changes its goal mid-run | Only the owner can change `goal` or `constraints`. The agent writes the change as an open question and stops |

### Risks

| Risk | Mitigation |
|---|---|
| Each box's `gh` login has admin rights on its own repo, so an agent could merge or edit the ruleset with a command the merge guard doesn't match | D1 option A replaces the login with an App token that has no administration rights, and the seed removes the old login (T13). For `<homelab-repo>`, see D3. (Repo ownership closed the cross-approval risk between the two identities.) |
| The builder and ame-stg run agent-supplied code as root | Neither holds secrets. The hypervisor's per-VM firewall limits their traffic (T3). Both rebuild from `<homelab-repo>` |
| The builder trusts `nix-remote` as a trusted user, which is root-equivalent on the builder and can plant store paths | The boxes' builder builds nothing that the owner deploys (D2, T11). It holds no secrets and no persistent data. It is rebuilt from `<homelab-repo>` |
| KM v0 is a git repo, which ADR-0022 replaces | Folders and frontmatter map one-to-one to collections and metadata, so a migration script can import it |
| The coordinator lives outside AME (ADR-0025), so its decisions live in project chat | Charters record each decision with its date, and stage reports copy the coordinator's summary into KM |
