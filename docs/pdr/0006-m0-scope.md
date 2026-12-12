# PDR-0006: Milestone 0 is two identities on one homelab machine

- Status: Accepted
- Date: 2026-12-09

## Context

The design covers portals, gateways, supervisor trees and KM. Building toward all of it at once would stall. The owner wants the fastest path to dogfooding.

## Decision

M0 is one homelab machine, declared in a single Nix flake, running a box per identity for user-a and user-b. Each box has Claude Code reachable from a terminal, from claude.ai/code and from a Claude project thread. M0 skips a portal, any identity provider beyond the OIDC provider for kubectl, and every API-mode component. The owner approved the definition of done as written in the [M0 plan](https://claude.ai/artifact/BCa2xsCj6ynBuVoqjqUmoR). The project-thread integration bar is "good enough" via Remote Control (ADR-0021).

## Consequences

- Deferred items each keep a hook in M0 (see DDD-0001's deferred table).
- The post-M0 roadmap (draft, not yet approved) picks up from here.
