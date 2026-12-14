# A Claude Code PreToolUse hook on Bash that refuses commands that merge, approve or
# review a pull request, change branch protection, or push to main.
# A person merges from outside the box, so an agent never lands its own change.
# shortcut: it matches command text, so a script the agent writes can get past it;
# replace with a token that has no merge or review rights once AME has its own GitHub App.
{ pkgs }:
pkgs.writeShellApplication {
  name = "ame-merge-guard";
  runtimeInputs = with pkgs; [
    jq
    gnugrep
  ];
  text = ''
    command=$(jq -r '.tool_input.command // empty')
    patterns=(
      'gh[[:space:]]+pr[[:space:]]+(merge|review)'
      'gh[[:space:]]+api.*(/merge|/reviews|/rulesets|/protection)'
      'gh[[:space:]]+api.*(mergePullRequest|PullRequestReview|PullRequestAutoMerge|RepositoryRuleset|BranchProtectionRule)'
      'git[[:space:]].*push.*[[:space:]:+](main|master)([[:space:]]|$)'
    )
    for p in "''${patterns[@]}"; do
      if grep -Eqi "$p" <<< "$command"; then
        echo "AME blocks this command: an agent may not merge, approve or review a pull request, change branch protection, or push to main. Open a pull request and leave the merge to a person." >&2
        exit 2
      fi
    done
  '';
}
