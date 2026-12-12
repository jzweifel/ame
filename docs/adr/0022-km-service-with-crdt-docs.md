# ADR-0022: KM is a service with CRDT documents; git is only an export

- Status: Accepted
- Date: 2026-12-12
- Supersedes: ADR-0009

## Context

ADR-0009 made git the KM system of record, one repo per circle. The owner pushed back: KM must be versioned, but nobody (human or agent) should think about commits or merges. It should feel like Google Docs or Confluence. Git also handles concurrent human and agent edits on one doc badly, producing merge conflicts that live editors merge automatically. With native web editing primary (PDR-0009), there is no local-file sync to bridge.

## Decision

KM is a small service that is the source of truth.

- **Storage:** each doc is a CRDT (Yjs or Automerge), so concurrent human and agent edits merge without conflicts or a commit step.
- **Versioning:** automatic on every save, each change stamped with its author (a person, or an agent plus run id).
- **ACLs:** per circle, held in the service. Widening a doc is a metadata change, not a move between repos.
- **Access:** a native web editor is primary. Agents read and write through MCP or a mounted folder that projects docs as Markdown. Obsidian or other local editors are optional.
- **Git:** an optional export (nightly or per session) to a mirror repo for a portable audit trail. Nobody edits it directly.
- Evaluate extending Outline before building an editor from scratch.

## Consequences

- Provenance is finer than git commits gave: every change carries its author and run.
- The widening App (ADR-0010) changes a doc's circle in the service instead of moving files; one-way widening must be enforced by the service.
- The at-rest secrets pass (ADR-0011) scans the service, not repos.
- The editor becomes a real product surface (presence, comments, watching an agent type) and a real build cost.
- The roadmap's M1 "KM v0" (one private git repo at `~/km`) is a stopgap until the service exists; its folders should map cleanly into the service.
