# ADR-0019: One StatefulSet box per identity in M0, agent-sandbox later

- Status: Accepted
- Date: 2026-12-09

In the context of M0 having one long-lived box per identity, facing the extra moving parts of kubernetes-sigs/agent-sandbox (Sandbox CRD, warm pools, gVisor or Kata), we decided for one StatefulSet per identity with a home PVC on local-path and against adopting agent-sandbox now, to achieve logins and transcripts that survive restarts with minimal setup, accepting that leased boxes, warm pools and stronger isolation come later; the box spec is one function so it can be swapped for a Sandbox CRD.
