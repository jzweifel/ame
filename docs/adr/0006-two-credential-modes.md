# ADR-0006: Two credential modes, with subscription use kept inside Anthropic's terms

- Status: Accepted
- Date: 2026-12-09

## Context

The owner wants to use Claude subscriptions (a personal plan at home, Team at work) as well as API keys. Anthropic's terms (checked 2026-12-09) allow a platform to host the unmodified Claude Code binary, with each user signing in through Anthropic's own flow. A platform must not collect, store or intermediate claude.ai tokens. The Agent SDK and `claude -p` draw from plan limits, which assume ordinary individual use. Third-party harnesses on subscription OAuth aren't allowed.

## Decision

Every run carries a credential mode.

- **Subscription mode:** unmodified Claude Code, interactive and attended. The user signs in inside their own box, and AME never reads or copies the credential. Traceability comes from Claude Code's OTel export, hooks and transcripts.
- **API mode:** any harness, platform-managed keys billed to the key owner, full capture at agentgateway. It unlocks schedules, webhooks, CI, auto-continue and supervisor trees.

The scheduler and CI integrations refuse subscription mode, so the platform enforces the boundary. The owner dogfoods on their personal plan, and features that need API mode are tracked as deferred.

## Consequences

- AME stays inside the terms without needing a legal review per feature.
- Much of the agent-tree and automation design can't be dogfooded until API keys are added.
- Codex's terms for subscription-style use are not yet checked.
