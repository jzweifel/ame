{ pkgs, ... }:
{
  instructions = "Read the repo's CLAUDE.md first.";
  packages = [ pkgs.jq ];
  permissions.allow = [ "Bash(nix flake check:*)" ];
  skills.hello = ../../skills/hello;
}
