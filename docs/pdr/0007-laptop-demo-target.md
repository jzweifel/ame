# PDR-0007: AME must demo on a work laptop without EKS

- Status: Accepted
- Date: 2026-12-09

In the context of wanting to show AME at work before any work deployment exists, facing the cost and approval needed for EKS, we decided that the same bundle must deploy to Rancher Desktop on the owner's work laptop with one command (`--profile demo`, fake identities in `examples/demo`), and against a homelab-only M0, to achieve a self-contained demo, accepting aarch64 image builds via a Nix Linux builder and that signing in at work must follow the employer's policy and the Team Owner's Remote Control toggle.
