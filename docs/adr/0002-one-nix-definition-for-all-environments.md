# ADR-0002: One Nix definition for dev box, agent box and production image

- Status: Accepted
- Date: 2026-12-09

## Context

Agents produce code in an environment that drifts from the human's dev shell and from production. Bugs that only reproduce in one of the three waste time, and a reviewer can't tell what toolchain an agent actually used.

## Decision

One Nix definition produces the human dev box, the agent box and the production image. Box images are built with `dockerTools.buildLayeredImage` for x86_64 and aarch64.

## Consequences

- The three environments stay identical by construction, and a run manifest can record a Nix store hash as the exact environment.
- Everything that goes into a box has to be packaged in Nix, which costs effort for tools that aren't in nixpkgs.
- Claude Code can't self-update inside a read-only image, so its version is pinned and upgraded by rebuilding (`DISABLE_AUTOUPDATER`).
- Flox remains an option for a friendlier front end over the same Nix base.
