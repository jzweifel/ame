# Run your own AME

This guide sets up AME for a few people on one Linux host. It is the path the reference deployment took, in the order that worked. Every option is in the [reference](../reference.md).

AME is experimental. Read [Known limits](../../README.md#status-and-roadmap) first.

## The shape of a deployment

AME is code. Your deployment's data lives in your own repo, a "consumer repo", which imports this flake:

```mermaid
flowchart LR
  AME["github:jzweifel/ame<br/>modules, lib, image"] --> Consumer
  subgraph Consumer["Your consumer repo"]
    Host["hosts/ame0<br/>NixOS config"]
    Ids["identities and layers"]
    Sec["sops secrets"]
    Dep["apps.deploy"]
  end
  Host -- "nixos-rebuild or colmena" --> VM["AME host VM"]
  Dep -- "nix run .#deploy" --> VM
```

You need:

- A Linux VM for the host, with disk for each box's volumes: 20 GiB of home and 40 GiB of Nix store by default (`homeSize`, `nixSize`). Volumes use k3s' local-path storage.
- A machine with Nix that deploys. On a Mac, add a Linux remote builder for the host's architecture.
- [sops](https://github.com/getsops/sops) for secrets. The reference deployment uses post-quantum age recipients.
- A tailnet, if people will ssh in. Tailscale or headscale both work.

## 1. The host

Import `ame-host` in the host's NixOS config. It sets up single-node k3s with secrets encryption and an audit log, Tailscale, and a hardened sshd.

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
            k3sTokenFile = "/run/secrets/k3s-token"; # from sops-nix, for example
          };
        }
      ];
    };
  };
}
```

Deploy it the way you deploy other NixOS hosts.

## 2. Identities and layers

One identity per person, keyed by GitHub login. Start with a company layer and one personal layer, and grow from there. See [Customize your stack](customize-your-stack.md).

```nix
myAme = ame.lib.mkAme {
  pkgs = import nixpkgs {
    system = "x86_64-linux";
    config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
  };
  profile = "homelab";
  identities.user-a = {
    git = { name = "User A"; email = "user-a@users.noreply.github.com"; };
    sshKeys = [ "ssh-ed25519 ..." ]; # from github.com/<login>.keys
  };
  layers = {
    company = ./ame/layers/company.nix;
    personal.user-a = ./ame/layers/personal/user-a.nix;
  };
  tailscaleLoginServer = "https://headscale.example.com"; # omit for Tailscale's own
};
```

The `homelab` profile turns on Remote Control, the Tailscale sidecar and an OIDC RoleBinding. The [reference](../reference.md#build-a-stack-with-libmkame) lists the profiles.

## 3. The deploy command

```nix
apps.aarch64-darwin.deploy = {
  type = "app";
  program = nixpkgs.lib.getExe (ame.lib.mkDeploy {
    pkgs = nixpkgs.legacyPackages.aarch64-darwin;
    ame = myAme;
    # Prints a one-time tailnet auth key. Runs once per new box.
    tailscaleAuthKeyCommand = "ssh root@headscale headscale preauthkeys create --user 2 --expiration 1h -o json | jq -r .key";
    defaultFlags = [ "--load" "k3s" "--ssh" "admin@ame0" ];
  });
};
```

Then:

```bash
nix run .#deploy -- --dry-run   # checks the cluster, changes nothing
nix run .#deploy
```

The deploy loads the image on the node over SSH (it needs passwordless sudo there), applies your sops secrets in memory, applies the bundle, creates tailnet keys for new boxes, and waits for every box.

## 4. First sign-in

Each person attaches to their box once and signs in to Claude Code. See [Use your box](use-your-box.md#first-time-sign-in).

At this point you have what milestone 0 delivered: boxes, Remote Control, and ssh over the tailnet.

## 5. Optional pieces

Add these when you need them. Each one is a few lines in the consumer repo.

| Piece | What it gives | How |
|---|---|---|
| OIDC for kubectl | People use `kubectl` as themselves, with the narrow `ame-box-owner` role in their own namespace | Set `ame.host.oidc` (`enable`, `issuerUrl`, `clientId`). Set an identity's `oidcUser` when its provider user name differs from the GitHub login |
| GitHub App | Boxes push and open PRs with short-lived tokens, never a person's token. Branch rules can then require a human review | Create an App with contents and pull request write access, install it on each account, set `githubApp.appId` and each identity's `github.installationId` and `github.repositories`. Put the key in the Secret `github-app` (key `private-key.pem`) in `ame-system`, through the deploy's `secrets` |
| Remote Nix builder | Builds in boxes run on a bigger machine | Set an identity's `nixBuilders`, open the builder's port with `egress`, and put the key in the Secret `box-credentials` |
| Staging host | Agents deploy and test changes somewhere other than production | A second host with the `staging` profile, reached through the identity's `egress`, `sshConfig` and a kubeconfig in `box-credentials` |
| Knowledge repo | A git repo cloned to `~/km` in the box. Without one, the box keeps a local `~/km` that never pushes | Seed the repo with `nix run .#km-init -- <dir> --remote <url>` and push it. Set `km.repo` and add the repo to `github.repositories`. Set `km.mode = "off"` for a box with no `~/km` |

## 6. Add a person

1. Add an entry to `identities`, and a personal layer if they want one.
2. If you use OIDC, create their user in the provider.
3. If you use the GitHub App, install it on their account and set `github.*`.
4. Deploy. The deploy makes the namespace, the box and its tailnet key.
5. They sign in once, as in step 4.

## Hardening checklist

- Give box nodes a tag on the tailnet, and a tailnet policy that lets people reach boxes but doesn't let boxes reach the rest of the tailnet or its subnet routes.
- Use the GitHub App with a ruleset on each repo: no pushes to `main`, a required code owner review, and no bypass for the App.
- Keep the deploy credentials and the App key off the boxes. The box namespaces hold only short-lived tokens.
- Put the builder and the staging host behind a firewall that their own root can't change, such as the hypervisor's.
- Read the [threat model](../design/ddd-0002-m1-attended-self-building.md#threat-model) for what the controls do and don't cover.
