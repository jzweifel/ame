# PDR-0012: Multiplayer chat and shared sessions (later milestone)

- Status: Proposed
- Date: 2026-12-12

## Context

As more work moves from Claude Desktop into AME, the owner wants a multiplayer chat surface like Claude Projects inside AME, using circles, where people can share live running sessions and coordinators.

## Decision (proposed)

- Every session has one **owner**, whose delegated identity the agent uses. Others get roles: **viewer** (watches live), **commenter** (messages are context, not instructions) and **driver** (can instruct; irreversible approvals still go to the owner or someone with authority in that circle).
- Every message is tagged with its author and role, and run records show who steered what.
- Viewing and commenting work in any credential mode. **Shared driving needs API mode**, because a teammate driving a session on someone's subscription is on the PDR-0004 defer list.
- **Fork:** copy a shared session's context into a new session under your own credentials.
- **Handoff to a person:** transfer ownership of a coordinator, with the charter as the contract.

## Consequences

- Cross-user prompt injection becomes real; the safeguard is enforcement outside the box (ADR-0007), not role tags.
- Not scheduled in the roadmap yet; the owner added it to the design notes as a later milestone.
