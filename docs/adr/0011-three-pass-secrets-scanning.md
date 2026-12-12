# ADR-0011: Three-pass secrets scanning for run records

- Status: Accepted
- Date: 2026-12-09

In the context of transcripts and tool calls being captured and later widened, facing the risk that a secret in a run record leaks to a broad audience, we decided for three passes (exact-match redaction of every AME-injected secret plus gitleaks or TruffleHog rules at capture; continuous scanning of all KM repos with a revoke-and-rotate playbook at rest; a rescan as a hard gate at widening) and against a single scan at capture, to achieve defense in depth for one-way publishing, accepting the cost of repeated scans and some false positives.
