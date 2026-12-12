# ADR-0004: Layered stack of company, org, team and personal layers

- Status: Accepted
- Date: 2026-12-09

## Context

Each developer wants to manage their own tools, skills, plugins, connectors and MCP servers. Organizations need to impose things that developers can't remove. Both have to work with one user today and many later.

## Decision

A user's effective environment is the merge of four layers: company, then org, then team, then personal. Users can't remove upper layers.

- A layer holds dev-shell binaries, workspace templates, skills, plugins, connectors, MCP servers, allowed models and budgets.
- Layers are declarative data (Nix modules now, possibly CRDs later) with explicit merge rules, even while there is only one user.
- In M0 the Nix module system does the merge, and upper layers use `lib.mkForce` where a lower layer must not win.

## Consequences

- Governance hooks exist from day one, matching PDR-0001.
- Merge rules (version overrides, conflicting skills, MCP allowlists) and the layer schema's versioning are still open questions.
- Without a portal, editing a layer is a code change and a rebuild, which is fine for two identities.
