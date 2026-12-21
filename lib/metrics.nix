# The metrics command: counts merged PRs that pass the trailer lint, run record links,
# /review-time comments and handoff verdicts over one window. It runs the trailer lint and
# ame-handoff themselves, so the rules it counts by have one copy.
{
  pkgs,
  # ame-handoff from ./handoff.nix.
  handoff,
}:
pkgs.writeShellApplication {
  name = "ame-metrics";
  # No gh here: it uses the one on PATH, which in a box reads the App token.
  runtimeInputs = with pkgs; [
    bash
    coreutils
    git
    gnugrep
    jq
  ];
  text = ''
    lint=${../ci/trailer-lint.sh}
    handoff=${pkgs.lib.getExe handoff}
  ''
  + builtins.readFile ./metrics.sh;
}
