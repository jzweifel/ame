# ADR-0029: SSH certificates sign runs, not gitsign

- Status: Accepted (owner, 2026-12-29), pending spikes M2-S6 and M2-S7 in DDD-0004
- Date: 2026-12-29

## Context

Widening (ADR-0010) must refuse a commit whose `AME-Run` trailer is forged, so commits need a signature that ties them to one run. ADR-0008 proposed keyless signing with Sigstore gitsign. gitsign gets a certificate from Fulcio, using an OIDC identity, and records it in the Rekor log. Public Sigstore would need an identity it accepts for each run, and by default writes the certificate to a public log. A private setup means running Fulcio, and a log or a timestamp service.

## Decision

- A small signer runs in the system namespace, next to the GitHub token minter. It holds an SSH certificate authority key that no box can reach.
- A box proves which pod it is with a short-lived Kubernetes token. The signer returns a short-lived SSH certificate for a key that the box made in memory. The certificate names the identity, the box and the run id.
- Git signs commits with its built-in SSH signing. The widening service verifies them with the authority's public key.
- This replaces gitsign in ADR-0008's proposed list.

## Consequences

- There is one small service to run, and no certificate authority stack.
- There is no transparency log. The signer's own log is the only record of what it signed, so it must be kept.
- Certificates expire, so verification must use the time the commit was first seen, not the time of the check.
- GitHub is not expected to mark these commits as verified. AME's own check is the one that counts.
- Ed25519 signatures are classical, so they are a tracked exception under ADR-0013, as gitsign would have been.
- If spike M2-S6 or M2-S7 fails, this decision is reopened.
