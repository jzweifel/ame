{ lib, ... }:
{
  instructions = "Follow the company engineering handbook.";
  permissions.deny = [ "Bash(gh pr merge:*)" ];
  allowedModels = [
    "opus"
    "sonnet"
  ];
  mcpServers.search = {
    type = "http";
    url = "https://search.example.com/mcp";
  };
  git.pull.rebase = lib.mkForce true;
}
