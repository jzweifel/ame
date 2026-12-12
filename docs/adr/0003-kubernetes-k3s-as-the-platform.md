# ADR-0003: Plain k3s as the target platform

- Status: Accepted
- Date: 2026-12-09

## Context

AME needs isolation, scheduling and a declarative API for many boxes and agents. It starts in the owner's homelab on the hypervisor but must also demo on a work laptop without EKS, and may later run at work.

## Decision

AME targets plain Kubernetes, specifically k3s. It must run on a single-node k3s server on the homelab and on Rancher Desktop (which runs k3s in a local VM). One Nix-built manifest bundle plus per-architecture images is applied with `nix run .#deploy -- --context <ctx>`, and a profile option (`homelab` or `demo`) switches target-specific defaults.

## Consequences

- No dependency on a cloud provider or managed Kubernetes.
- No GitOps tool (Flux, Argo) is needed at first; the bundle is applied directly.
- Anything that only works on one target (for example Tailscale-only access) needs a fallback on the other (`kubectl port-forward`).
- Talos remains a possible future host OS but isn't chosen.
