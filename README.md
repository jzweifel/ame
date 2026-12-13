# ame

AME (Agent Management Environment) runs a reproducible agent box for each developer identity on plain k3s. This repo is the code. Each deployment keeps its data (identities, layers, secrets and hosts) in its own consumer repo that imports this flake ([ADR-0017](docs/adr/0017-ame-as-standalone-flake.md)).

Design records are in [docs/](docs/README.md).

## Flake outputs

| Output | What it is |
|---|---|
| `nixosModules.ame-host` | The AME host: a single-node k3s server with secrets encryption, Tailscale 1.106 or later, an sshd that offers only ML-KEM key exchange, and optional OIDC login for kubectl |
| `nixosConfigurations.example-host` | A minimal host that uses `ame-host`, so `nix flake check` evaluates the module |
| `lib.mkAme` | The layer engine: merges each identity's layers, renders them for Claude Code, and builds the Kubernetes manifest bundle |
| `checks.<system>.mk-ame` | Builds `lib.mkAme` on the fake stack in `examples/stack` and tests the result |
| `checks.<system>.box` | A NixOS VM test that runs a box from the fake stack in Docker and checks it over SSH |

The checks exist only for `x86_64-linux` and `aarch64-linux`, because the box image is Linux only. On a Mac, run them through a Linux remote builder.

`apps.deploy` and `examples/demo` come in later M0 steps.

## Build a stack with `lib.mkAme`

```nix
ame.lib.mkAme {
  # The cluster's architecture. The box image carries Claude Code, which is unfree.
  pkgs = import nixpkgs {
    system = "x86_64-linux";
    config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
  };
  profile = "homelab"; # or "staging" or "demo"
  identities.user-a = {
    git = { name = "User A"; email = "user-a@example.com"; };
    sshKeys = [ "ssh-ed25519 ..." ];
    layers = { orgs = [ "eng" ]; teams = [ "ame" ]; };
  };
  layers = {
    company = ./layers/company.nix;
    org.eng = ./layers/org/eng.nix;
    team.ame = ./layers/team/ame.nix;
    personal.user-a = ./layers/personal/user-a.nix;
  };
}
```

Each layer is a Nix module with the options in [lib/layer.nix](lib/layer.nix): `packages`, `skills`, `mcpServers`, `permissions`, `instructions`, `allowedModels`, `git` and `harness`. Lists add up across layers. An upper layer uses `lib.mkForce` where a lower layer must not win.

The result has these attributes:

| Attribute | What it is |
|---|---|
| `stacks.<login>` | A store path per identity. `managed/` mirrors `/etc/claude-code` (company, org and team layers), `user/` mirrors `~/.claude` (personal layer), `user-mcp.json` holds personal MCP servers, `etc/` holds `gitconfig` and `ssh/authorized_keys`, and `env/` holds the packages |
| `bundle` | One JSON `List` for `kubectl apply -f`: per identity a Namespace `u-<login>`, a Service and a StatefulSet `box-<login>` with a home PVC on local-path, and on `homelab` a RoleBinding that makes `oidc:<login>` admin in its namespace |
| `manifests` | The same objects as a Nix list |
| `image` | The box image as a Docker archive. It holds every identity's stack, so all boxes run the same image |
| `imageRef` | `ame-box:<tag>`, the name the StatefulSets use. The tag is a hash of the image's inputs, so a change to any stack rolls the boxes |

| Profile | OIDC RoleBinding | Remote Control | Tailscale Service annotation |
|---|---|---|---|
| `homelab` | Yes | On | Yes |
| `staging` | No | Off | Yes |
| `demo` | No | On | No |

## The box

There is no registry: the deploy step loads `image` into the node, and the StatefulSets use `imagePullPolicy: IfNotPresent`. The container starts as root, under `tini`, and the entrypoint does this:

1. It adds the identity as uid 1000 and gives it the home volume.
2. It links `/etc/claude-code` to the stack's managed scope.
3. It copies the personal layer's `settings.json` and `CLAUDE.md` into `~/.claude`, links its skills, and merges its MCP servers into `~/.claude.json`. The layer owns these paths, so edits made in the box last until the next restart. MCP servers that the user added stay.
4. It keeps the SSH host key on the home volume, so the key stays the same across restarts.
5. It starts a tmux session `main` as the identity. If Remote Control is on, a `remote-control` window runs `claude remote-control --spawn worktree --name box-<login>` and restarts it when it exits.
6. It runs sshd, which offers only ML-KEM key exchange and takes keys only from the stack's `authorized_keys`. Sessions get the stack's packages on `PATH`, the stack's gitconfig and the pod's `AME_*` variables.

Company, org and team MCP servers must be remote (`http` or `sse`), because Claude Code's `managedMcpServers` takes only remote servers. A personal layer can add any server.

## Use it from a consumer repo

```nix
{
  inputs.ame.url = "github:jzweifel/ame";

  outputs = { nixpkgs, ame, ... }: {
    nixosConfigurations.ame0 = nixpkgs.lib.nixosSystem {
      modules = [
        ame.nixosModules.ame-host
        ./hosts/ame0
        {
          ame.host = {
            enable = true;
            k3sTokenFile = "/run/secrets/k3s-token";
            oidc = {
              enable = true;
              issuerUrl = "https://<oidc-provider>";
              clientId = "k3s";
            };
          };
        }
      ];
    };
  };
}
```

## Check it

This repo uses SHA-256 git objects, which the Nix git fetcher can't open yet. Use a `path:` flake reference for local commands:

```bash
nix flake check path:.
```
