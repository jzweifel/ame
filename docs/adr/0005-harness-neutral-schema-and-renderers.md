# ADR-0005: Harness-neutral layer schema, with harness profile as its own layer field

- Status: Accepted
- Date: 2026-12-09

## Context

Users pick their own harness (PDR-0003), from Claude Code or Codex through to a minimal bash-only agent. Layer data must not be tied to any one harness's config format.

## Decision

The layer schema is harness-neutral. A harness profile is its own selectable layer field. Each harness has a renderer, a function from merged layers to that harness's files. Claude Code is the first renderer:

- Company, org and team layers render to the managed scope (`/etc/claude-code/managed-settings.json`, `/etc/claude-code/CLAUDE.md`, managed MCP, read-only skills in the image).
- The personal layer renders to the user scope (`~/.claude/...`).

Golden paths are written once and delivered to both credential modes (ADR-0006).

## Consequences

- Adding Codex or a custom harness means writing a renderer, not changing the schema.
- Claude Code's list-merging across scopes gives "can add, can't remove" for free.
- Each renderer has to map concepts that a harness may not support, which can lose fidelity.
