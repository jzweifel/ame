# ame

AME (Agent Management Environment) runs a reproducible agent box for each developer identity on plain k3s. This repo is the code. Each deployment keeps its data (identities, layers, secrets and hosts) in its own consumer repo that imports this flake ([ADR-0017](docs/adr/0017-ame-as-standalone-flake.md)).

Design records are in [docs/](docs/README.md).

## Flake outputs

| Output | What it is |
|---|---|
| `nixosModules.ame-host` | The AME host: a single-node k3s server with secrets encryption, Tailscale 1.106 or later, an sshd that offers only ML-KEM key exchange, and optional OIDC login for kubectl |
| `nixosConfigurations.example-host` | A minimal host that uses `ame-host`, so `nix flake check` evaluates the module |

The layer engine (`lib.mkAme`), the box image, `apps.deploy` and `examples/demo` come in later M0 steps.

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
