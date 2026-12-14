{ pkgs, ... }:
{
  instructions = "Add a test for each change.";
  packages = [ pkgs.jq ];
  permissions.allow = [ "Bash(jq:*)" ];
}
