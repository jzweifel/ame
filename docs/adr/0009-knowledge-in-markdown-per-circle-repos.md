# ADR-0009: Knowledge is Markdown in git, one repo per privacy circle

- Status: Superseded by ADR-0022
- Date: 2026-12-09

## Context

Agents and humans produce stage reports, handoffs and docs that need to outlive any session. The owner wants an Obsidian-style vault, shared by default, with privacy circles for person, team, org and company, where the author picks the reach.

## Decision

- Knowledge is plain Markdown in git, with one repo per circle. Repo permissions are the ACLs, and widening a doc means moving it to a broader circle's repo.
- Each person's vault is the union of the circles they can read, mounted into their box and their agents' boxes.
- Frontmatter carries the author, run id and stack hash.
- Run records are KM docs, so a reviewer goes from PR to trailer to run manifest to transcript.
- Sufficiently privileged access reads everything.
- It complements Confluence, Google Docs and artifacts, and doesn't replace them.

## Consequences

- No new storage system to run; git hosting does access control and history.
- Moving a doc between repos loses its in-repo history, and "one-way" widening relies on that move.
- Search needs a separate layer (ADR-0014).
