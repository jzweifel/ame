# ADR-0023: Agents deploy only to staging, never to the cluster they run on

- Status: Accepted
- Date: 2026-12-12

## Context

From M1, agents build AME inside AME boxes on ame0. An agent that deploys a broken change to ame0 can break its own box and lock itself (and the owner) out.

## Decision

- A separate NixOS VM, `ame-stg`, runs the same `ame-host` module with a `staging` profile and fake identities. It is its own VM, not a namespace on ame0 (owner, 2026-12-12).
- Agents deploy with `nix run .#deploy -- --context ame-stg`. Their kubeconfig has no context for ame0.
- Promoting to ame0 stays a human action (the owner merges, tags, and ame0 picks up the tag on rebuild) until M4, when a gated canary with automatic rollback may take over.

## Consequences

- One more VM to run and keep in sync with ame0.
- A rollback to the previous tag must be rehearsed (an M1 exit criterion).
