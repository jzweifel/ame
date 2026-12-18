# Customize your stack

What a box gets comes from layers. A layer is a small Nix module. Layers stack in this order, and each identity picks which org and team layers apply to it:

```mermaid
flowchart LR
  C["company<br/>everyone"] --> O["org<br/>by identity's orgs"] --> T["team<br/>by identity's teams"] --> P["personal<br/>one identity"]
  P --> R["Claude Code settings<br/>in the box"]
```

Company, org and team layers become Claude Code's managed settings in `/etc/claude-code`, which the box user can't change. The personal layer becomes `~/.claude`.

## A layer

```nix
# layers/team/platform.nix
{ pkgs, ... }:
{
  packages = [ pkgs.jq pkgs.kubectl ];

  instructions = ''
    Add a test for each change.
  '';

  skills.release-notes = ./skills/release-notes; # a directory with SKILL.md

  mcpServers.docs = {
    type = "http";
    url = "https://docs.example.com/mcp";
  };

  permissions = {
    allow = [ "Bash(jq:*)" ];
    deny = [ "Bash(gh pr merge:*)" ];
  };
}
```

| Option | What it does | Across layers |
|---|---|---|
| `packages` | Puts packages on the box's `PATH` | Adds up |
| `skills` | Claude Code skills by name | Adds up |
| `mcpServers` | MCP servers by name, in the `.mcp.json` shape | Adds up. Company, org and team servers must be remote (`http` or `sse`). A personal layer can add any kind |
| `permissions.allow`, `ask`, `deny` | Claude Code tool permission rules | Adds up |
| `instructions` | Text for the agent. Upper layers go to the managed `CLAUDE.md`, the personal layer to `~/.claude/CLAUDE.md` | Joined |
| `allowedModels` | Models the agent may use. Unset allows all | Adds up |
| `git` | gitconfig sections | Merged |

[lib/layer.nix](../../lib/layer.nix) defines them. Where a lower layer must not override an upper one, the upper layer uses `lib.mkForce`.

## Wire layers to identities

Layers and identities live in your consumer repo, next to the host config:

```nix
ame.lib.mkAme {
  # ...
  identities.user-a = {
    git = { name = "User A"; email = "user-a@example.com"; };
    layers = { orgs = [ "eng" ]; teams = [ "platform" ]; };
  };
  layers = {
    company = ./layers/company.nix;
    org.eng = ./layers/org/eng.nix;
    team.platform = ./layers/team/platform.nix;
    personal.user-a = ./layers/personal/user-a.nix;
  };
}
```

## Roll it out

Run your deploy (`nix run .#deploy` in the consumer repo). The image tag is a hash of every stack, so any layer change builds a new image and rolls every box. Home directories stay.

## Try a change in the demo

In this repo, edit [examples/demo/layers/platform.nix](../../examples/demo/layers/platform.nix), for example add `pkgs.htop` to `packages`, and run `nix run path:.#deploy` again. Then attach to `user-a`'s box, as in [Try AME on a laptop](try-it-on-a-laptop.md), and run `htop --version`.

`user-a` is on the `platform` team, so it gets `htop`. `user-b` isn't, so it doesn't.
