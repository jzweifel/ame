# AME decision records and designs

Format and conventions: see [ADR-0001](adr/0001-record-architecture-decisions.md). ADRs use Nygard's format, or a Y-statement for lower-stakes decisions. PDRs are product decision records in the same shape. Designs are an HLD plus DDDs (detailed designs). Backfilled on 2026-12-09 from the design notes and M0 plan, and on 2026-12-12 from the brainstorm and roadmap threads. "Proposed" means not yet explicitly agreed by the owner.

This folder is the canonical copy, in the AME repo on GitHub.

New to AME? Start with the [README](../README.md), the [architecture overview](architecture.md) and the [guides](guides/): [try it on a laptop](guides/try-it-on-a-laptop.md), [use your box](guides/use-your-box.md), [customize your stack](guides/customize-your-stack.md) and [run your own](guides/run-your-own.md). Options, outputs and deploy flags are in the [reference](reference.md).

How we work: [process.md](process.md) (living). Milestone retrospectives: [retros/](retros/), starting with [M0](retros/m0.md) and [M1](retros/m1.md), which holds the M1 exit measurement. Design reviews and spike records: [reviews/](reviews/), starting with the [M1 design review](reviews/m1-design.md), the [M1 spikes](reviews/m1-spikes.md) and the [exec limit spike](reviews/m1-exec-limit-spike.md). Spikes on design assumptions: [spikes/](spikes/), starting with [K-S1](spikes/k-s1-km-writers.md) and its [script](spikes/k-s1-km-writers.sh). The [DDD-0003 staging checks](spikes/ddd-0003-dod-checks.md) record its definition of done.

## ADRs

| # | Title | Status |
|---|---|---|
| 0001 | [Record architecture decisions](adr/0001-record-architecture-decisions.md) | Accepted |
| 0002 | [One Nix definition for all environments](adr/0002-one-nix-definition-for-all-environments.md) | Accepted |
| 0003 | [Plain k3s as the target platform](adr/0003-kubernetes-k3s-as-the-platform.md) | Accepted |
| 0004 | [Layered stack model](adr/0004-layered-stack-model.md) | Accepted |
| 0005 | [Harness-neutral schema and renderers](adr/0005-harness-neutral-schema-and-renderers.md) | Accepted |
| 0006 | [Two credential modes](adr/0006-two-credential-modes.md) | Accepted |
| 0007 | [Enforcement outside the box](adr/0007-enforcement-outside-the-box.md) (Y) | Accepted |
| 0008 | [Identity, attribution and run traceability](adr/0008-identity-attribution-and-run-traceability.md) | Accepted, parts Proposed |
| 0009 | [Knowledge in Markdown, one repo per circle](adr/0009-knowledge-in-markdown-per-circle-repos.md) | Superseded by 0022 |
| 0010 | [Provenance follows the artifact](adr/0010-provenance-follows-the-artifact.md) | Accepted |
| 0011 | [Three-pass secrets scanning](adr/0011-three-pass-secrets-scanning.md) (Y) | Accepted |
| 0012 | [Agent trees and disposable sessions](adr/0012-agent-trees-and-disposable-sessions.md) | Accepted |
| 0013 | [Post-quantum crypto policy](adr/0013-post-quantum-crypto-policy.md) | Accepted |
| 0014 | [diderot as search layer](adr/0014-diderot-as-search-layer.md) (Y) | Proposed |
| 0015 | [Decision primitive and decision models](adr/0015-decision-primitive-and-decision-models.md) (Y) | Proposed |
| 0016 | [sops with PQ age](adr/0016-sops-with-pq-age.md) | Accepted |
| 0017 | [AME as a standalone flake](adr/0017-ame-as-standalone-flake.md) | Accepted |
| 0018 | [ame0 as a VM, not an LXC](adr/0018-ame0-as-a-vm.md) (Y) | Accepted |
| 0019 | [StatefulSet boxes in M0](adr/0019-boxes-as-statefulsets-in-m0.md) (Y) | Accepted |
| 0020 | [Box access over Tailscale with tmux](adr/0020-box-access-over-tailscale-with-tmux.md) (Y) | Accepted |
| 0021 | [Project threads via Remote Control](adr/0021-project-threads-via-remote-control.md) (Y) | Accepted |
| 0022 | [KM service with CRDT docs](adr/0022-km-service-with-crdt-docs.md) | Accepted |
| 0023 | [Agents never deploy their own floor](adr/0023-agents-never-deploy-their-own-floor.md) | Accepted |
| 0024 | [Constitutional paths stay human](adr/0024-constitutional-paths-stay-human.md) (Y) | Accepted |
| 0025 | [Claude project as first supervisor](adr/0025-claude-project-as-first-supervisor.md) (Y) | Accepted |
| 0026 | [Remote Nix builder for boxes](adr/0026-remote-nix-builder-for-boxes.md) (Y) | Accepted |
| 0027 | [Agents push through an AME GitHub App](adr/0027-agents-push-through-a-github-app.md) | Accepted |
| 0028 | [Box owners get a narrow role](adr/0028-box-owners-get-a-narrow-role.md) (Y) | Accepted |
| 0029 | [SSH certificates sign runs](adr/0029-ssh-certificates-sign-runs.md) | Accepted, pending spikes |

## PDRs

| # | Title | Status |
|---|---|---|
| 0001 | [Productivity first, governance from day one](pdr/0001-productivity-first-governance-from-day-one.md) | Accepted |
| 0002 | [Homelab first](pdr/0002-homelab-first.md) (Y) | Accepted |
| 0003 | [Harness choice is the user's](pdr/0003-harness-choice-is-the-users.md) (Y) | Accepted |
| 0004 | [Support Claude subscriptions](pdr/0004-support-claude-subscriptions.md) | Accepted |
| 0005 | [KM complements existing tools](pdr/0005-km-complements-existing-tools.md) (Y) | Accepted, amended by 0009 |
| 0006 | [M0 scope](pdr/0006-m0-scope.md) | Accepted |
| 0007 | [Laptop demo target](pdr/0007-laptop-demo-target.md) (Y) | Accepted |
| 0008 | [Handoff approval](pdr/0008-handoff-approval.md) | Accepted |
| 0009 | [Native KM editing in AME](pdr/0009-native-km-editing-in-ame.md) (Y) | Accepted |
| 0010 | [AME builds itself](pdr/0010-ame-builds-itself.md) | Accepted, M2 gate amended 2026-12-29 |
| 0011 | [Both identities do agent work and review](pdr/0011-both-identities-do-agent-work-and-review.md) (Y) | Accepted, amended 2026-12-13 |
| 0012 | [Multiplayer sessions](pdr/0012-multiplayer-sessions.md) | Proposed |

## Designs

| Doc | Status |
|---|---|
| [HLD-0001: AME platform](design/hld-0001-ame-platform.md) | Draft |
| [DDD-0001: M0 homelab boxes](design/ddd-0001-m0-homelab-boxes.md) | Draft |
| [DDD-0002: M1 seed and attended dogfooding loop](design/ddd-0002-m1-attended-self-building.md) | M1 exited 2026-12-23, [gaps carried into M2](retros/m1.md#close-out-and-remeasure-dec-23) |
| [DDD-0003: KM v0 seed and boxes without a KM repo](design/ddd-0003-km-seed-and-km-optional-boxes.md) | Draft |
| [DDD-0004: M2, agents run the backlog](design/ddd-0004-m2-agents-run-the-backlog.md) | Draft, decisions made 2026-12-29 |
