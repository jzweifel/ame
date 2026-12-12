# PDR-0003: Harness choice belongs to the user

- Status: Accepted
- Date: 2026-12-09

In the context of developers having strong preferences about their agent tooling, facing a choice between standardizing on one harness and supporting many, we decided to let each user pick, from a walled garden (Claude Code or Codex) to a minimal bash-only agent, and against a single blessed harness, to achieve adoption without forcing a workflow, accepting the cost of a renderer per harness (ADR-0005) and that some features (subscription mode) only work with unmodified Claude Code.
