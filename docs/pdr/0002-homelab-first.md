# PDR-0002: Start as a personal homelab platform

- Status: Accepted
- Date: 2026-12-09

In the context of an unproven idea, facing the overhead of building for a team from the start, we decided to start AME as the owner's personal platform on their homelab (hypervisor, NixOS fleet, tailnet, the OIDC provider), and against targeting work first, to achieve fast dogfooding on real projects, accepting that a work deployment may later need changes (Team plans, self-hosted environments, EKS), which the portability (ADR-0003) and packaging (ADR-0017) decisions are meant to keep cheap.
