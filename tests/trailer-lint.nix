# A fast check of the trailer lint script, without GitHub.
{ pkgs }:
pkgs.runCommand "check-trailer-lint"
  {
    nativeBuildInputs = with pkgs; [
      git
      jq
      shellcheck
    ];
  }
  ''
    mkdir work
    cd work
    shellcheck ${../ci/trailer-lint.sh}
    bash ${./trailer-lint.sh} ${../ci/trailer-lint.sh}
    touch $out
  ''
