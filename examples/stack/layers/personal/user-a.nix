{ pkgs, ... }:
{
  instructions = "Prefer short answers.";
  packages = [ pkgs.ripgrep ];
  permissions.allow = [ "Bash(rg:*)" ];
  # A lower layer can't override a value an upper layer set with mkForce.
  git.pull.rebase = false;
  mcpServers.notes = {
    type = "stdio";
    command = "notes-mcp";
  };
}
