# PDR-0004: Support Claude subscriptions, and defer unattended features until API mode

- Status: Accepted
- Date: 2026-12-09

## Context

Most developers already pay for a Claude plan: Team at work, a personal plan at home. Requiring API keys would make AME expensive to try. But subscription terms rule out unattended and third-party-harness use (ADR-0006).

## Decision

AME supports Claude subscriptions within Anthropic's terms. The owner dogfoods on their personal plan. These features are deferred until API models are added: cron or webhook runs with no one attending, many parallel agents around the clock, CI-triggered agents, agents spawning agents for someone else, shared boxes driven by a non-subscriber, and always-on supervisors or auto-continued handoffs.

## Consequences

- AME is cheap to adopt, but its most ambitious features need API keys.
- Two boxes on one personal plan share plan limits, so usage stays attended.
