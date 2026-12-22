# AME architecture

This page shows what AME is made of today, as a user or operator sees it. The [HLD](design/hld-0001-ame-platform.md) has the full target design, including parts that don't exist yet. The [reference](reference.md) has every option.

## The big picture

One AME host runs k3s. Each developer identity gets a namespace `u-<login>` with one box in it. A box is a pod with a persistent home volume, so a box keeps its files, sign-ins and sessions across restarts and image updates.

```mermaid
flowchart LR
  Dev["Developer<br/>browser, phone,<br/>terminal, kubectl"]

  subgraph Outside["Outside the cluster"]
    AN["Anthropic<br/>Remote Control relay, models"]
    TS["Tailnet"]
    OIDC["OIDC provider"]
    GH["GitHub"]
  end

  subgraph Host["AME host (NixOS VM, k3s)"]
    subgraph A["namespace u-user-a"]
      BA["box-user-a"]
    end
    subgraph B["namespace u-user-b"]
      BB["box-user-b"]
    end
    subgraph SYS["namespace ame-system"]
      M["GitHub token minter"]
    end
  end

  Dev -- "claude.ai/code" --> AN
  BA -- "outbound session" --> AN
  Dev -- "ssh" --> TS
  TS -- "box-user-a" --> BA
  Dev -- "kubectl as oidc user" --> Host
  OIDC -. "login" .- Dev
  M -- "token per box" --> BA
  M --> BB
  BA -- "git push, gh" --> GH
```

What each part does:

| Part | Job |
|---|---|
| AME host | A NixOS VM from the `ame-host` module: single-node k3s with secrets encryption and an API audit log, an sshd that offers only post-quantum key exchange, and optional OIDC for `kubectl` |
| Box | Claude Code, tmux, sshd and the identity's tools, built by Nix. Runs as the identity's user, uid 1000 |
| Tailscale sidecar | Puts the box on the tailnet as `box-<login>`, so a person can ssh in. The box container can't touch it |
| Token minter | Holds the GitHub App key outside every box namespace. Every 30 minutes it writes a short-lived token, scoped to the identity's repos, into the box's namespace |
| OIDC | People log in to `kubectl` as `oidc:<user>`, with a narrow `ame-box-owner` role in their own namespace only |

## Inside a box

```mermaid
flowchart LR
  subgraph Pod["Pod box-user-a-0"]
    direction TB
    Init["init: nix-store<br/>copies the image's closure<br/>to the nix volume"]
    subgraph BoxC["container: box"]
      Tmux["tmux session main"]
      RC["window remote-control<br/>claude remote-control<br/>--spawn worktree"]
      Sh["your shells"]
      Sshd["sshd"]
      Tmux --- RC
      Tmux --- Sh
    end
    TSC["container: tailscale<br/>userspace mode"]
  end
  Home[("home volume<br/>~/work, ~/.claude, sign-ins")]
  Nix[("nix volume<br/>/nix store")]
  Creds[["Secrets: github-token,<br/>box-credentials"]]
  BoxC --- Home
  BoxC --- Nix
  Creds -. "read-only mounts" .-> BoxC
  TSC -- "inbound ssh over loopback" --> Sshd
```

When a box starts, its entrypoint:

1. creates the identity's user and gives it the home volume;
2. links the company, org and team settings to `/etc/claude-code`, where the user can't edit them, and copies the personal layer into `~/.claude`;
3. starts tmux session `main`, with a `remote-control` window that restarts Claude Remote Control if it exits;
4. runs sshd, which accepts only the keys in the identity's stack.

The [reference](reference.md#the-box) lists every step.

## How a config becomes a box

Everything a box has comes from Nix. Layers stack from company down to personal. `mkAme` merges them per identity, renders them as Claude Code settings, and builds one image and one manifest bundle. `mkDeploy` puts both on the cluster.

```mermaid
flowchart LR
  subgraph Layers["Layers (Nix modules)"]
    C["company"] --> O["org"] --> T["team"] --> P["personal"]
  end
  I["identities<br/>login, git, ssh keys,<br/>layers, egress, GitHub"]
  Layers --> MK["lib.mkAme"]
  I --> MK
  MK --> S["stack per identity<br/>managed settings, skills,<br/>MCP servers, packages"]
  S --> IMG["box image<br/>(one for all identities)"]
  MK --> BUN["manifest bundle<br/>namespaces, StatefulSets,<br/>NetworkPolicies, RBAC"]
  IMG & BUN --> DEP["lib.mkDeploy<br/>nix run .#deploy"]
  SOPS["sops secrets<br/>decrypted in memory"] --> DEP
  DEP --> K["k3s"]
```

The image tag is a hash of its inputs, so any change to any layer rolls the boxes. There is no registry: the deploy loads the image straight into the node's container runtime.

## Working from a browser or phone

The box runs `claude remote-control` itself. It connects out to Anthropic, so the box needs no inbound port for this. You pick the box from Claude Code on the web or in the Claude app, and each new session gets its own git worktree in `~/work`.

```mermaid
sequenceDiagram
  actor You
  participant Web as claude.ai/code or Claude app
  participant AN as Anthropic
  participant RC as box: claude remote-control
  participant WT as new worktree in ~/work

  RC->>AN: register as box-user-a (outbound)
  You->>Web: open a session on box-user-a
  Web->>AN: start session
  AN->>RC: session request
  RC->>WT: spawn a Claude Code session
  WT-->>You: messages, tool use, results
  Note over WT: Files, git and tools run in the box.<br/>Closing the browser doesn't stop the session.
```

See Anthropic's [Remote Control docs](https://code.claude.com/docs/en/remote-control) for the client side.

## The agent change loop

AME uses itself to build itself. An agent in a box changes the code, proves it on a staging host, and opens a draft PR. A person reviews and merges. The box can't merge, can't approve, and can't reach the production host.

```mermaid
sequenceDiagram
  actor Owner
  participant Agent as box-user-a (agent)
  participant B as builder VM
  participant Stg as ame-stg
  participant GH as GitHub (via App token)
  participant Prod as AME host

  Owner->>Agent: task, from a thread or an issue
  Agent->>B: nix build fast-checks (remote build)
  Agent->>Stg: deploy fake boxes, smoke test
  Agent->>GH: push branch, open draft PR
  GH-->>Owner: review request (code owners)
  Owner->>GH: review and merge
  Owner->>Prod: deploy from main
  Note over Agent,Prod: The box holds no production credentials,<br/>and its network policy blocks the host.
```

## What a box can reach

Controls sit outside the box, so they hold even when an agent goes wrong.

```mermaid
flowchart LR
  Box["box-user-a"]
  Box -->|allowed| Internet["Internet<br/>Anthropic, GitHub, Nix caches"]
  Box -->|"allowed per identity<br/>(egress rules)"| Allowed["builder VM :22<br/>ame-stg :22, :6443"]
  Box -.->|blocked by NetworkPolicy| LAN["other private addresses,<br/>the AME host's API and ssh"]
  Box -.->|"no credentials"| Prod["production deploys"]
  Box -.->|"App token can't"| Merge["merge, approve,<br/>push to main, edit rules"]
```

| Control | Where it lives | What it stops |
|---|---|---|
| NetworkPolicy per box | Kubernetes | Reaching private networks, except the hosts an identity's `egress` names |
| Pod Security baseline | Kubernetes | Privileged pods, host mounts |
| `ame-box-owner` role | Kubernetes RBAC | A person's or a stolen kubeconfig's writes to NetworkPolicy, RBAC and Secrets, and reads of Secrets |
| GitHub App token | GitHub rulesets | Pushes to `main`, merges without a code owner's review, tag and ruleset changes |
| Merge guard hook | Claude Code managed settings | Merge and approve commands. A guardrail, not a wall |
| Commit trailers | git hooks in the box | Commits without `AME-Run` and `AME-Stack`, so every change traces to a run and a stack |
| Builder and staging firewalls | Hypervisor, outside the VMs | The builder and ame-stg reaching the rest of the network |

## Where it's going

```mermaid
flowchart LR
  M0["M0: boxes<br/>done"] --> M1["M1: AME builds itself,<br/>attended<br/>in progress"]
  M1 --> M2["M2: agents run<br/>the backlog"]
  M2 --> M3["M3+: API mode, gateway,<br/>supervisors, KM service"]
```

The [decision records](README.md) explain each step.
