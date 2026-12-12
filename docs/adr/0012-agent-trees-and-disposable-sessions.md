# ADR-0012: Fixed-depth agent trees with disposable sessions

- Status: Accepted
- Date: 2026-12-09

## Context

Long sessions accumulate context, get compacted and become precious. The owner wants cloud-only coordinators like Claude Code projects, with thin-context workers doing specific or noisy tasks.

## Decision

- Agents form trees of fixed depth to start: project, then thread, then task.
- Supervisors are cloud-only, long-lived and cheap, and hold the goal and project context. They can attach a box or the user's machine on approval.
- Workers have thin context, are short-lived and lease a box only when they have hands-on work.
- Briefs with KM pointers flow down. Results, artifacts and short summaries flow up, never raw context.
- Each tier has its own egress allowlist and token budget. Irreversible steps bubble up to the supervisor that has a human attached.
- Every level is cheap to dispose of and recreate. Durable state lives in KM; session context is only a cache.
- Each agent has a charter (goal, constraints, decisions, open questions) and a rolling handoff note. Recycle is one action: write the handoff, kill the session, spawn a fresh one from charter, handoff and recent runs. Policy triggers it.
- The model is a charter or phase field (for example Fable for a gnarly phase, Opus normally), constrained by layers. Switching models is a recycle.

## Consequences

- kagent is the best fit for cloud-only supervisors (A2A).
- Always-on supervisors need API mode (ADR-0006), so this is deferred past M0.
- Charter and handoff templates are still open.
