# DDD-0001: M0 homelab boxes

- Status: Draft (plan approved by the owner 2026-12-09)
- Date: 2026-12-09
- Parent: HLD-0001
- Source: [AME milestone 0 plan](https://claude.ai/artifact/BCa2xsCj6ynBuVoqjqUmoR)

Scope: one NixOS VM (ame0) running k3s with a box per identity (user-a, user-b), each with Claude Code reachable from a terminal, claude.ai/code and a Claude project thread. Same bundle deploys to Rancher Desktop. See PDR-0006 for the definition of done.

## Data Model

**Identity** (`identities.nix` in the homelab repo), one attribute set per GitHub login:

| Field | Meaning |
|---|---|
| `login` | GitHub login; names the namespace `u-<login>` and service `box-<login>` |
| `git` | Author name and email |
| `sshKeys` | Pulled from `github.com/<login>.keys` at build |
| `layers` | Which org and team layers apply |
| `credentialMode` | Always `subscription` in M0 (hook for ADR-0006) |

**Layer** (`layers/{company,org/<org>,team/<team>,personal/<login>}.nix`), harness-neutral options: `packages`, `skills`, `mcpServers`, `permissions`, `instructions`, `allowedModels`, `git`. Merged by the Nix module system; upper layers use `lib.mkForce` where a lower one must not win.

**Per-identity Kubernetes objects:** Namespace `u-<login>`, StatefulSet (one replica), PVC on local-path for `/home/<login>`, a Tailscale sidecar that exposes sshd as `box-<login>` (ADR-0020 amendment: the operator waits for headscale 0.30), RoleBinding giving the OIDC user admin in its namespace only.

**Run trailers** on commits: `Co-Authored-By: <model>`, `AME-Run: <claude-session-id>`, `AME-Stack: <hash>`.

## APIs

| Interface | Shape |
|---|---|
| `lib.mkAme { identities, layers, profile }` | Returns the manifest bundle and rendered stacks |
| Renderer | `mergedLayers -> files`; Claude Code renderer writes managed scope (`/etc/claude-code/…`) for upper layers and user scope (`~/.claude/…`) for personal |
| `nix run .#deploy -- --context <ctx> --profile homelab\|demo` | sops-decrypts in memory, pipes Secrets and the bundle to `kubectl apply` |
| `nixosModules.ame-host` | k3s server, Tailscale pin, sshd ML-KEM-only KEX, OIDC flags for the OIDC provider |
| Box entrypoint | Starts sshd, tmux, and a supervised `claude remote-control --spawn worktree --name box-<login>` |
| Company-layer hooks | Claude Code `SessionStart` exports session id and stack hash; git `prepare-commit-msg` appends trailers |

## Sequence Diagrams

**Deploy from nothing**

```mermaid
sequenceDiagram
  participant J as Owner
  participant H as homelab flake
  participant V as ame0 (NixOS)
  participant K as k3s
  J->>H: nixos-rebuild switch
  H->>V: build host (k3s, Tailscale, sops-nix)
  V->>K: start single-node server
  J->>K: nix run .#deploy --context ame0
  K->>K: namespaces, StatefulSets, PVCs, Services per identity
```

**First login and drop-in**

```mermaid
sequenceDiagram
  participant J as Owner (laptop)
  participant T as Tailscale sidecar
  participant B as box-user-a
  J->>T: ssh box-user-a
  T->>B: proxy to sshd (ML-KEM KEX)
  B-->>J: tmux session
  J->>B: claude auth login (paste code once)
  J->>B: gh auth login
  Note over B: credentials stay on the PVC, AME never reads them
```

**Project thread commits in a box**

```mermaid
sequenceDiagram
  participant P as Claude project thread
  participant R as remote-control server (box)
  participant W as git worktree
  participant G as GitHub
  P->>R: run in folder /home/<login>/work/<repo>
  R->>W: new session in its own worktree
  Note over R: SessionStart hook exports session id + stack hash
  W->>W: commit, prepare-commit-msg adds AME-Run, AME-Stack
  W->>G: push
```

## Error Handling

| Failure | Handling |
|---|---|
| Remote Control stalls on its one-time enable prompt under the supervisor | Accept once by hand in tmux (choice is saved); worst case run it in the foreground window |
| Remote Control server offline about 10 minutes | Server gives up; the supervisor restarts it, and the thread resumes |
| `claude auth login` with no browser | Login prints a URL and takes a pasted code over SSH |
| Two boxes look alike in the project picker (same claude.ai account) | Distinct `--name` values and folder paths per identity |
| Claude Code tries to self-update in a read-only image | Version pinned, `DISABLE_AUTOUPDATER` set, upgrade by rebuild |
| k3s OIDC flags with the OIDC provider don't work | Static kubeconfig per identity via kubelogin; the OIDC provider follows in M1 |
| Peer or client without PQ key exchange | sshd offers ML-KEM only so old SSH clients fail closed; Tailscale versions pinned and checked with `tailscale status --verbose` |
| Plan limits shared by two boxes | Attended use only; watch usage in `/status` |
| Missing or malformed trailers | Not blocking in M0; becomes a PR comment once the widening App exists (ADR-0010) |
