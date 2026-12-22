# A fast check of the commit hook: the run, stack and model trailers.
{ pkgs, runTrailers }:
pkgs.runCommand "check-run-trailers"
  {
    nativeBuildInputs = [
      pkgs.git
      pkgs.jq
    ];
  }
  ''
    mkdir work
    cd work
    bash ${./run-trailers.sh} ${pkgs.lib.getExe runTrailers.prepareCommitMsg}
    touch $out
  ''
