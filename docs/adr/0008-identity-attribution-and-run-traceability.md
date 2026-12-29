# ADR-0008: Agent work carries the developer's identity and traces to an exact run

- Status: Accepted (signing, delegated tokens and OTel are Proposed)
- Date: 2026-12-09

## Context

Governance needs every agent change to answer: who is responsible, which model helped, and exactly what happened. Reviewers should be able to go from a PR to the transcript and tool calls behind it.

## Decision

Accepted:

- Commits are authored by the developer, with a `Co-Authored-By:` trailer for the model.
- Commits carry an `AME-Run: <run-id>` trailer (and in M0, `AME-Stack: <hash>`) pointing to the transcript. The trailer format is fixed now.
- In M0 the run id is the Claude Code session id, written by a company-layer `SessionStart` hook and added by a `prepare-commit-msg` hook.

Proposed (from the design notes, not yet built or explicitly agreed):

- Delegated identity: each run gets a short-lived token minted on behalf of the developer (OAuth token exchange, RFC 8693). Unattended automations use a service principal acting for the owning developer.
- Keyless per-run signing with Sigstore gitsign makes trailers verifiable.
- Run id equals the OpenTelemetry trace id, using the GenAI semantic conventions, so an agent tree shows up as one trace.
- A run manifest records layer versions, Nix store hash, harness profile, credential mode, model, transcript and tool calls.
- Shell activity that bypasses the gateway is captured by recording the tmux session.

## Consequences

- Without signing, trailers can be spoofed, which is why widening (ADR-0010) must verify signatures once gitsign lands.
- gitsign signatures are classical, so they are a tracked exception under ADR-0013.

## Note (2026-12-29): SSH certificates replace gitsign

[ADR-0029](0029-ssh-certificates-sign-runs.md) signs runs with SSH certificates from a signer in the cluster, not with gitsign.
