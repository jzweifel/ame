# A fast check of ame-handoff, the helper of the handoff and resume skills, without a VM.
{
  pkgs,
  km,
  handoff,
}:
pkgs.runCommand "check-handoff"
  {
    nativeBuildInputs = [
      handoff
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
    bash ${./handoff.sh}
    touch $out
  ''
