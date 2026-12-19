# A fast check of run capture and its redaction, without a VM.
{
  pkgs,
  km,
  runCapture,
}:
pkgs.runCommand "check-run-capture"
  {
    nativeBuildInputs = [
      runCapture.capture
      runCapture.commitLog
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
    bash ${./run-capture.sh}
    touch $out
  ''
