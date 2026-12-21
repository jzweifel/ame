# A fast check of ame-metrics, with a fake gh and a scratch KM repo.
{
  pkgs,
  metrics,
}:
pkgs.runCommand "check-metrics"
  {
    nativeBuildInputs = [
      metrics
      pkgs.git
      pkgs.jq
    ];
  }
  ''
    mkdir work
    cd work
    bash ${./metrics.sh}
    touch $out
  ''
