# PDR-0010: After M0, AME builds itself, climbing an evidence-gated autonomy ladder

- Status: Accepted
- Date: 2026-12-12
- Source: [AME roadmap: building itself after M0](https://claude.ai/artifact/JTtgqoxSrYJ3RazH38cZvN)

## Context

The owner wants AME to build itself as much as possible once M0 exists. Autonomy has to grow without breaking the subscription terms (PDR-0004) or AME's own governance.

## Decision

AME's own boxes, layers and KM become where AME is developed. Each milestone ships what the next needs to build itself with less of the owner's time:

| Milestone | Theme | Credential mode |
|---|---|---|
| M1 | AME builds AME, attended | Subscription |
| M2 | Agents run the backlog; judge in shadow | Subscription |
| M3 | Gated autonomy (decide-or-escalate, judge replaces manual approval) | API |
| M4 | Unattended loops, gated canary to ame0 | API |
| M5+ | Self-improving golden paths, work deployment | Both |

- Each milestone ends on evidence, not a date. The owner confirmed the gates (2026-12-12): M1 needs at least 10 agent PRs and a 70% share of merges from AME runs; M2 needs at least 90% judge agreement on the last 50 handoffs.
- The headline metrics are the share of merged AME PRs from AME runs and the owner's minutes per merged PR.
- Every session ends by filing friction as issues, which is the main self-improvement loop.

## Consequences

- Later milestones stay rough on purpose and get rewritten when the one before is half done.
- M3 can't start until API models are added.

## Note (2026-12-29): planted failures join the M2 gate

The owner approved 8 of 9 handoffs in M1, so a judge that always passes would score 89% against the 90% bar. The owner keeps the gate of 90% agreement over the last 50 real handoffs, and adds a second one: the judge must also fail about 10 handoffs that are broken on purpose. [DDD-0004](../design/ddd-0004-m2-agents-run-the-backlog.md) says how.
