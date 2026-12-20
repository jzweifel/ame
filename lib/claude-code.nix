# The Claude Code renderer. It turns merged layers into files, as a
# list of { path; text } or { path; source } entries relative to the stack root.
# Upper layers go to the managed scope (managed/ mirrors /etc/claude-code).
# The personal layer goes to the user scope (user/ mirrors ~/.claude).
{ lib }:
let
  settings =
    layer:
    lib.filterAttrs (_: v: v != null && v != { }) {
      permissions = lib.filterAttrs (_: v: v != [ ]) layer.permissions;
      availableModels = layer.allowedModels;
    };

  json = path: value: {
    inherit path;
    text = builtins.toJSON value;
  };

  instructions =
    path: layer:
    lib.optional (layer.instructions != "") {
      inherit path;
      text = layer.instructions;
    };

  skills =
    dir: layer:
    lib.mapAttrsToList (name: source: {
      path = "${dir}/${name}";
      inherit source;
    }) layer.skills;

  # managedMcpServers takes only remote servers. managed-mcp.json would take
  # stdio servers too, but it stops users from adding servers of their own.
  checkRemote =
    servers:
    let
      local = lib.attrNames (
        lib.filterAttrs (
          _: s:
          !(builtins.elem (s.type or null) [
            "http"
            "sse"
          ])
        ) servers
      );
    in
    if local == [ ] then
      servers
    else
      throw "ame: MCP servers in company, org and team layers must have type \"http\" or \"sse\" (Claude Code managedMcpServers). Move these to a personal layer or make them remote: ${lib.concatStringsSep ", " local}";
in
{
  upper,
  personal,
  # Command that exports the session id and model for the run trailers.
  sessionStartHook,
  # Command that syncs ~/km in the background and reports KM problems to the session.
  kmSessionStartHook,
  # Command that refuses Bash commands that merge or approve pull requests.
  mergeGuardHook,
  # Command that refuses bulk git add, so agents stage files by name.
  addGuardHook,
  # Command that writes the run record to ~/km, from the Stop and SessionEnd hooks.
  runCaptureHook,
}:
[
  (json "managed/managed-settings.json" (
    settings upper
    // {
      hooks.SessionStart = [
        {
          hooks = [
            {
              type = "command";
              command = sessionStartHook;
            }
            {
              type = "command";
              command = kmSessionStartHook;
              # The sync itself runs in the background, so this only waits for the status check.
              timeout = 20;
            }
          ];
        }
      ];
      hooks.PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = mergeGuardHook;
            }
            {
              type = "command";
              command = addGuardHook;
            }
          ];
        }
      ];
      # Both hand the capture to a background worker, so neither delays the session.
      hooks.Stop = [
        {
          hooks = [
            {
              type = "command";
              command = runCaptureHook;
            }
          ];
        }
      ];
      hooks.SessionEnd = [
        {
          hooks = [
            {
              type = "command";
              command = runCaptureHook;
            }
          ];
        }
      ];
    }
    // lib.optionalAttrs (upper.mcpServers != { }) {
      managedMcpServers = checkRemote upper.mcpServers;
    }
  ))
  (json "user/settings.json" (settings personal))
  # Claude Code reads user MCP servers from ~/.claude.json, which also holds
  # login state, so the box entrypoint merges this file in.
  (json "user-mcp.json" { mcpServers = personal.mcpServers; })
]
++ instructions "managed/CLAUDE.md" upper
++ instructions "user/CLAUDE.md" personal
++ skills "managed/.claude/skills" upper
++ skills "user/skills" personal
