# ADR-0017: AME is its own flake; the homelab repo holds the data

- Status: Accepted
- Date: 2026-12-09

## Context

AME should run in the owner's homelab, in a laptop demo, and maybe at work. Mixing AME's code with homelab data would force a fork for each new deployment.

## Decision

AME is a standalone flake in its own repo (`ame`, hosted on GitHub) that ships the code: `nixosModules.ame-host`, `lib.mkAme` (layer schema, merge rules, Claude Code renderer, bundle builder), the base box image, `apps.deploy` and `examples/demo`. `<homelab-repo>` imports it and holds the data: `identities.nix`, layers, sops secrets and the ame0 host.

## Consequences

- Secrets stay beside the data they unlock, and AME versions and tags releases on its own.
- A work deployment is a new consumer repo, not a fork.
- Consumers pin AME by tag; `--override-input ame path:../ame` covers developing both at once.
- Neither repo exists yet.
