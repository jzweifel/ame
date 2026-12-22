# ame

**Claude Code in the cloud, one box per developer, on a Kubernetes cluster you run.**

AME (Agent Management Environment) gives each developer a long-lived, reproducible Linux box on plain k3s. Claude Code runs in it, signed in with that developer's own Claude account. You reach it from a browser or phone through Claude's Remote Control, or from a terminal over Tailscale and tmux. The whole stack, from the host to the tools and skills in each box, is one Nix definition.

Why bother, when you can run Claude Code on a laptop?

- **It keeps working when the laptop closes.** Sessions live in the box, so you can start a task at a desk and check on it from a phone.
- **Every box is built the same way.** Tools, skills, MCP servers and permissions come from layers (company, org, team, personal), so a team shares one setup and each person adds their own.
- **Guardrails live outside the agent.** Network policy, Kubernetes RBAC and short-lived GitHub tokens limit what a box can do, whatever the agent decides.
- **It is yours.** It runs on your hardware, or on a laptop with Rancher Desktop for a demo. There is no registry and no hosted control plane.

> **Status: experimental.** One person runs AME on a homelab and uses it to build AME itself. Milestone 0 (boxes, Remote Control, Tailscale, OIDC, deploy) is done. Milestone 1 (agents in boxes build and stage AME changes, with a person reviewing every PR) is in progress. Expect breaking changes. See [Status and roadmap](#status-and-roadmap).

## How it fits together

```mermaid
flowchart LR
  subgraph You
    Web["Browser or phone<br/>claude.ai/code, Claude app"]
    Term["Terminal or IDE"]
  end
  subgraph Host["AME host: one NixOS VM running k3s"]
    subgraph NS["One namespace per developer, such as u-user-a"]
      Box["Box pod<br/>Claude Code, tmux, sshd, Nix"]
    end
    Minter["GitHub token minter<br/>(ame-system)"]
  end
  Anthropic["Anthropic<br/>(Remote Control, models)"]
  GH["GitHub"]
  Builder["Nix builder VM"]
  Stg["Staging host<br/>ame-stg"]

  Web --> Anthropic
  Box -- "claude remote-control<br/>(outbound only)" --> Anthropic
  Term -- "Tailscale: ssh + tmux" --> Box
  Minter -- "short-lived App token" --> Box
  Box -- "push branch, open draft PR" --> GH
  Box -- "nix builds" --> Builder
  Box -- "test deploys" --> Stg
```

The [architecture overview](docs/architecture.md) has more diagrams: inside a box, how layers become a box, the Remote Control flow, the agent change loop, and what a box can reach.

## Get started

| I want to... | Read |
|---|---|
| See it running on my laptop in about 15 minutes | [Try AME on a laptop](docs/guides/try-it-on-a-laptop.md) |
| Use a box someone set up for me | [Use your box](docs/guides/use-your-box.md) |
| Give my box or my team's boxes their own tools, skills and rules | [Customize your stack](docs/guides/customize-your-stack.md) |
| Run AME on my own server for a few people | [Run your own AME](docs/guides/run-your-own.md) |
| Look up an option, an output or a deploy flag | [Reference](docs/reference.md) |
| Understand why it is built this way | [Decision records and designs](docs/README.md) |

## What you need

- A Claude plan that includes Claude Code, for each person. Each person signs in inside their own box. AME never shares or stores model credentials for you.
- Nix with flakes, on the machine that deploys.
- A Linux machine or VM for k3s, or Rancher Desktop for a demo. Box images are Linux only, so a Mac needs a Linux Nix builder.
- For remote access from a terminal: a Tailscale tailnet (Tailscale or headscale).
- Optional: an OIDC provider for `kubectl` logins, a GitHub App for agent pushes, a builder VM and a staging host.

## Status and roadmap

| Milestone | Goal | State |
|---|---|---|
| M0 | A box per identity on k3s, reached through Remote Control and Tailscale, with OIDC, Pod Security and network policy, deployed by one command, and a laptop demo | Done |
| M1 | AME builds itself, attended: agents in boxes change AME, test on a staging host and open draft PRs, and a person reviews and merges every one | Seed live, features in progress |
| M2 | Agents work through a backlog with less attention, with handoffs and run records | Planned |
| M3+ | API mode through an LLM gateway, cloud supervisors, a knowledge service | Ideas |

Known limits today:

- Subscription mode only. Each person signs in to Claude Code in their box. API keys and a gateway come later.
- One k3s node. Boxes are StatefulSets with local volumes.
- Boxes reach the tailnet through a Tailscale sidecar per box. Give box nodes a tag and a tailnet policy that allows only what they need.
- The process, the retros and every decision are in [docs/](docs/README.md).

## Repo layout

| Path | What it holds |
|---|---|
| `lib/` | `mkAme` (layers to stacks, image and manifests), `mkDeploy`, the box image, the identity and layer schemas |
| `modules/ame-host.nix` | The NixOS module for the k3s host |
| `examples/` | Fake identities and layers for the demo, the staging host and the tests |
| `skills/` | Skills that AME ships, such as `ame-dev` for agents that change AME |
| `tests/` | Nix checks and NixOS VM tests |
| `docs/` | Guides, reference, architecture, and the decision records |

## Check it

This repo uses SHA-256 git objects, which the Nix git fetcher can't open yet. Use a `path:` flake reference for local commands:

```bash
nix build -L --no-link path:.#fast-checks  # lint, unit and eval checks
nix flake check path:.                     # every check, VM tests included
```
