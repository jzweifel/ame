# ADR-0001: Record architecture decisions

- Status: Accepted
- Date: 2026-12-09

## Context

AME is being designed through many brainstorm threads, and decisions are scattered across chat, a design notes doc and an M0 plan. Later threads and agents start without that context, so they need one durable, linkable place for what was decided and why.

## Decision

We keep architecture decisions as numbered Markdown files under `adr/`, using Michael Nygard's format: Status, Context, Decision, Consequences.

Lower-stakes decisions may use a single Y-statement instead of the full format:

> In the context of *X*, facing *Y*, we decided for *Z* and against *W*, to achieve *Q*, accepting *D*.

Product decisions (scope, UX, audience) go under `pdr/` in the same shape. Designs go under `design/` as an HLD plus DDDs (detailed design docs).

Records are immutable once Accepted. To change one, write a new record that supersedes it and set the old one's status to "Superseded by ADR-NNNN".

The records live in `docs/` of the AME repo, hosted on GitHub.

## Consequences

- New threads and agents can read the decision log instead of re-asking the owner.
- Records written on 2026-12-09 are backfilled from the design notes and M0 plan, so their context is reconstructed, not contemporaneous.
- "Proposed" status marks ideas from the design notes that the owner has not explicitly agreed to.
