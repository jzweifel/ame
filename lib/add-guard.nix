# A Claude Code PreToolUse hook on Bash that refuses bulk `git add`, so an agent stages files by name.
{ pkgs }:
pkgs.writeShellApplication {
  name = "ame-add-guard";
  runtimeInputs = [ pkgs.jq ];
  text = builtins.readFile ./add-guard.sh;
}
