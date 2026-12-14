{ pkgs, ... }:
{
  instructions = "This box is an AME demo. Its identity and repositories are fake.";
  packages = [ pkgs.ripgrep ];
  permissions.deny = [ "Bash(gh pr merge:*)" ];
}
