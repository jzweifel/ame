# ADR-0016: Secrets in git with sops and post-quantum age recipients only

- Status: Accepted
- Date: 2026-12-09

## Context

M0 needs a few secrets (Tailscale operator OAuth client, k3s token, the OIDC provider client config) declared alongside the flake, under the PQ policy (ADR-0013). age 1.3 added hybrid ML-KEM-768 recipients (`age1pq1…`), age 1.4 made them the default, and SOPS 3.12.1 supports them natively.

## Decision

- AME secrets are sops files encrypted only to `age1pq1` recipients: the owner's admin key and a dedicated ame0 host key. They are not derived from SSH keys, which have no PQ path.
- AME secrets get their own `.sops.yaml` rule, since age 1.4 refuses to mix PQ and classic recipients in one file.
- `nix run .#deploy` decrypts in memory and pipes Secrets to `kubectl apply`, so plaintext never touches the Nix store or disk. sops-nix still handles host-level secrets.
- Claude and GitHub logins are typed into each box by the owner and never go into sops.

## Consequences

- Requires SOPS 3.12.1 or later everywhere secrets are edited.
- Migrating existing fleet secrets later needs `sops rotate`, not just `updatekeys`, and the old data key stays readable in git history.
