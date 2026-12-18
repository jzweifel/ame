# A fast check of ame-km and km-init, without a VM.
{ pkgs, km }:
pkgs.runCommand "check-km"
  {
    nativeBuildInputs = [
      km.ameKm
      km.kmInit
      pkgs.git
      pkgs.yq-go
    ];
  }
  ''
    mkdir work
    cd work
    bash ${./km.sh}
    touch $out
  ''
