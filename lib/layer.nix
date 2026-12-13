# The harness-neutral layer schema (ADR-0004, ADR-0005). Every layer file is a
# module that sets these options. lib.evalModules merges a stack of layers.
{ lib, ... }:
let
  inherit (lib) mkOption types;
in
{
  options = {
    harness = mkOption {
      type = types.enum [ "claude-code" ];
      default = "claude-code";
      description = "Harness profile. Claude Code is the only renderer so far.";
    };

    packages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      description = "Packages on the box's PATH.";
    };

    skills = mkOption {
      type = types.attrsOf types.path;
      default = { };
      description = "Skills by name. Each value is a directory that holds SKILL.md.";
    };

    mcpServers = mkOption {
      type = types.attrsOf (types.attrsOf types.anything);
      default = { };
      description = "MCP servers by name, in the .mcp.json server shape.";
    };

    permissions = {
      allow = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Tool permission rules that run without asking.";
      };
      ask = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Tool permission rules that always ask.";
      };
      deny = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Tool permission rules that never run.";
      };
    };

    instructions = mkOption {
      type = types.lines;
      default = "";
      description = "Instructions for the agent, joined across layers.";
    };

    allowedModels = mkOption {
      type = types.nullOr (types.listOf types.str);
      default = null;
      description = "Models the agent may use. null allows every model.";
    };

    git = mkOption {
      type = types.attrsOf (types.attrsOf types.anything);
      default = { };
      example = {
        pull.rebase = true;
      };
      description = "gitconfig sections, rendered to the box's system gitconfig.";
    };
  };
}
