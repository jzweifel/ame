# PDR-0008: Handoffs stop for approval by default; a judge replaces manual approval later

- Status: Accepted
- Date: 2026-12-09

## Context

When a session is recycled (ADR-0012), the fresh session might misunderstand the goal. Approving every handoff by hand doesn't scale, but trusting them blindly risks silent drift.

## Decision

- By default the fresh session states its understanding and first move, then waits for the user or its parent.
- For top-level sessions, the owner approves manually at first. A handoff judge (fresh context, ideally a different model, pass or fail with specific gaps) runs in shadow mode, and manual approval is toggled off once the judge agrees often enough. On fail, keep or query the old session; never retry silently.
- Optional auto-continue (API mode only) has a parent drift check against the charter, caps on consecutive unattended handoffs and budget, and an "auto-continued, unreviewed" mark in the run record.

## Consequences

- The agreement threshold for retiring manual approval is still open.
- A decision model may do first-pass judging (ADR-0015).
