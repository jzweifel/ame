# A fast check of the bulk-add guard: commands it must refuse and commands it must allow.
{ pkgs, addGuard }:
pkgs.runCommand "check-add-guard" { nativeBuildInputs = [ pkgs.jq ]; } ''
  bash ${./add-guard.sh} ${pkgs.lib.getExe addGuard}
  touch $out
''
