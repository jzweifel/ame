# ADR-0014: diderot as the search-and-ask layer, not the system of record

- Status: Proposed
- Date: 2026-12-09

In the context of KM repos and run records that reviewers and agents need to query, facing the need for scoped retrieval over Markdown and agent sessions with an MCP interface, we lean toward bluesky-social/diderot as the search-and-ask layer plus a small structured index for exact PR-to-run lookups, and against making any search index the system of record, to achieve circle-scoped search without locking in, accepting that diderot is vector-only and early-stage.
