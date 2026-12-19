{ pkgs, ... }:
{
  instructions = ''
    Read the repo's CLAUDE.md first.
    Read and write ~/km only as the km skill says: through ame-km, never with git.
  '';
  packages = [ pkgs.jq ];
  permissions.allow = [ "Bash(nix flake check:*)" ];
  skills.hello = ../../skills/hello;
  skills.km = ../../../../skills/km;
  skills.handoff = ../../../../skills/handoff;
  skills.resume = ../../../../skills/resume;
}
