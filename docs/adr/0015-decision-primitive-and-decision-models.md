# ADR-0015: A "decision" platform primitive with escalation

- Status: Proposed
- Date: 2026-12-09

In the context of many small judgment calls (handoff checks, drift checks, routing, reranking, triage), facing the cost and latency of running a large LLM judge for each, we propose a typed "decision" primitive (a typed question, a confidence threshold, and an escalation chain from a System One decision model such as TypeSafe AI's Jev, to an LLM judge, to a human, with every verdict logged in the run record) and against one LLM judge for everything, to achieve cheap fast decisions that escalate when unsure, accepting that decision models are API-only and must never be the only gate for security decisions or code correctness.
