# A fast check of ame-charter, the charter generator, without GitHub.
{ pkgs, km }:
let
  charter = import ../lib/charter.nix { inherit pkgs km; };
in
pkgs.runCommand "check-charter"
  {
    nativeBuildInputs = [
      charter
      km.ameKm
      km.kmInit
      pkgs.git
      pkgs.jq
      pkgs.yq-go
    ];
  }
  ''
    mkdir work
    cd work
    bash ${./charter.sh}
    touch $out
  ''
