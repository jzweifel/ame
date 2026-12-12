# HLD-0001: AME platform

- Status: Draft
- Date: 2026-12-09 (updated 2026-12-12)
- Sources: [AME design notes](https://claude.ai/artifact/MofCMGiCKfhmtDwLiBDLba), ADR-0002 to ADR-0026

## Architecture Overview

AME (Agent Management Environment) is a Kubernetes platform where every developer manages a layered stack of tools, skills and agents, and every agent works in an isolated, reproducible box built from the same Nix definition as the human's dev box and the production image.

```mermaid
flowchart TB
  subgraph Human
    Mac[Mac / IDE / claude.ai]
  end
  subgraph Cluster[k3s cluster]
    Sup[Cloud supervisors\nkagent, API mode]
    Box[Agent and dev boxes\nagent-sandbox]
    GW[agentgateway\nLLM + MCP traffic]
  end
  Layers[(Layer data\ncompany/org/team/personal)]
  KM[(KM service\nCRDT docs, circle ACLs)]
  GH[GitHub + widening App]
  Mac -- Tailscale, ssh/tmux, IDE remote --> Box
  Layers -- rendered per harness --> Box
  Sup -- briefs down / results up --> Box
  Box -- API mode --> GW
  Box -- commits with AME-Run trailers --> GH
  Box -- run records --> KM
  GH -- widen run records --> KM
```

Principles: productivity first with governance from day one (PDR-0001); enforcement outside the box (ADR-0007); durable state in KM, sessions are caches (ADR-0012).

## Components

| Component | Responsibility | Choice | Decision |
|---|---|---|---|
| Cluster | Scheduling, isolation, declarative API | k3s (homelab), Rancher Desktop (demo) | ADR-0003 |
| Environments | Identical dev box, agent box and prod image | Nix | ADR-0002 |
| Boxes | Isolated workspace per agent or person, leased not owned | StatefulSet in M0; agent-sandbox later | ADR-0019 |
| Layer engine | Merge company, org, team, personal layers | Nix module system, later maybe CRDs | ADR-0004 |
| Renderers | Turn merged layers into harness config | Claude Code first | ADR-0005 |
| Gateway | LLM and MCP routing, budgets, policy, capture | agentgateway (API mode) | ADR-0006 |
| Supervisors | Long-lived, cloud-only tree roots | kagent (API mode) | ADR-0012 |
| Identity | Delegated per-run identity | OIDC provider; RFC 8693 token exchange (proposed) | ADR-0008 |
| KM | Versioned docs with circle ACLs, web editor, MCP and mount for agents | KM service on CRDTs (maybe extend Outline); git as export | ADR-0022, PDR-0009 |
| Widening App | Publish run records to a PR's audience | GitHub App | ADR-0010 |
| Search | Scoped search-and-ask over KM and sessions | diderot (proposed) | ADR-0014 |
| Decisions | Typed decide-or-escalate primitive | Decision model, LLM judge, human (proposed) | ADR-0015 |
| Staging | Where agents deploy their changes | `ame-stg` VM | ADR-0023 |
| Builder | Nix checks and VM tests for boxes | Remote builder VM | ADR-0026 |
| Portal | UI for managing a stack | Deferred | PDR-0006 |

## Interfaces

- **Human to box:** Tailscale, then ssh into tmux, IDE remote (VS Code, Zed, Cursor), or Claude Remote Control from claude.ai/code and project threads (ADR-0020, ADR-0021).
- **Layer data to harness:** a renderer function from merged layers to files, for example Claude Code's managed and user scopes (ADR-0005).
- **Box to model provider:** subscription mode goes direct from unmodified Claude Code; API mode goes through agentgateway (ADR-0006).
- **Commit to run:** `Co-Authored-By`, `AME-Run` and `AME-Stack` trailers (ADR-0008).
- **Supervisor to worker:** briefs with KM pointers down; results, artifacts and short summaries up (ADR-0012).
- **GitHub to KM:** `pull_request` webhooks to the widening App, which verifies and widens run records' circle in the KM service (ADR-0010, ADR-0022).
- **Decision primitive:** typed question plus threshold, returns a verdict or escalates; verdicts logged in the run record (ADR-0015).

## Deployment

- One Nix-built manifest bundle plus per-architecture box images, applied with `nix run .#deploy -- --context <ctx> [--profile homelab|demo]` (ADR-0003).
- Code lives in the `ame` repo on GitHub; each deployment's data lives in a consumer repo such as `<homelab-repo>` (ADR-0017).
- Secrets: sops with PQ age recipients, decrypted in memory at deploy (ADR-0016). All confidentiality is PQ (ADR-0013).
- Homelab: a NixOS VM, ame0, on the hypervisor (ADR-0018), plus `ame-stg` for agent deploys (ADR-0023). Constitutional paths are CODEOWNERS-protected (ADR-0024). Demo: Rancher Desktop on a laptop (PDR-0007).

## Open questions

- Layer merge rules and schema versioning.
- Codex sign-in terms for subscription-style use.
- Charter and handoff note templates; the judge's agreement threshold.
