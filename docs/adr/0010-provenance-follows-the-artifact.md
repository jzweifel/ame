# ADR-0010: Provenance follows the artifact

- Status: Accepted
- Date: 2026-12-09

## Context

Run records start private to their author. When the work ships to a shared place such as a PR, reviewers need to see the run behind it without the author doing anything.

## Decision

Shipping work to a shared place publishes its run record at that place's scope. Widening is automated and best effort.

- A GitHub App subscribes to `pull_request` events, reads `AME-Run` trailers and widens the linked run records to the repo's circle.
- Before widening, it verifies the commit signature and that the run's owner is the commit author or someone who delegated to them, so spoofed trailers can't exfiltrate private runs.
- Missing or broken trailers produce a PR comment and never block the merge.
- Widening is one-way; force-pushes don't un-publish.
- Auto-widening is capped at the company circle. Public repos need an explicit human action.
- Draft PRs widen on ready-for-review.

## Consequences

- A transcript can end up visible to more people than its author expected, so secrets handling (ADR-0011) must be strong.
- Depends on commit signing (ADR-0008), which is deferred past M0.
