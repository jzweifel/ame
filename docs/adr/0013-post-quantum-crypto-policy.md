# ADR-0013: Post-quantum confidentiality now, classical signatures as tracked exceptions

- Status: Accepted
- Date: 2026-12-09

## Context

Secrets and traffic captured today could be decrypted later by a quantum-capable attacker ("harvest now, decrypt later"). PQ key exchange is widely available in 2026; PQ signatures mostly aren't.

## Decision

- All confidentiality is post-quantum now: hybrid ML-KEM key exchange everywhere AME controls it (Tailscale 1.106+, OpenSSH `mlkem768x25519-sha256` only, Go TLS `X25519MLKEM768`) and PQ age for secrets (ADR-0016).
- Classical signatures are allowed only as listed exceptions (SSH host and user keys, TLS certificates, the OIDC provider passkeys and JWTs, gitsign), each retired when its tool ships ML-DSA or SLH-DSA.
- Any new component must state its key exchange and signature algorithms before joining the stack.

## Consequences

- Old clients fail closed on SSH; older Tailscale peers silently fall back, so versions are pinned and checked.
- The exception list needs upkeep.
