# A fast check of ame-friction, without GitHub.
{ pkgs, friction }:
pkgs.runCommand "check-friction"
  {
    nativeBuildInputs = [
      friction
      pkgs.jq
      pkgs.yq-go
    ];
  }
  ''
    mkdir work
    cd work
    bash ${./friction.sh}
    touch $out
  ''
