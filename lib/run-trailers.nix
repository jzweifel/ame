# Run trailers: commits made in a Claude Code session name the run, the stack and the model.
# A Claude Code SessionStart hook writes the session id into the session's environment, and
# a git prepare-commit-msg hook turns it into trailers.
{ pkgs }:
{
  sessionStart = pkgs.writeShellApplication {
    name = "ame-session-start";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      input=$(cat)
      run=$(jq -r '.session_id // empty' <<< "$input")
      # Claude Code runs this file before each Bash command of the session.
      if [[ -n ''${CLAUDE_ENV_FILE:-} && -n $run ]]; then
        printf 'export AME_RUN=%q\n' "$run" >> "$CLAUDE_ENV_FILE"
      fi
    '';
  };

  prepareCommitMsg = pkgs.writeShellApplication {
    name = "ame-prepare-commit-msg";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      git
      gnugrep
      gnused
      jq
    ];
    text = builtins.readFile ./prepare-commit-msg.sh;
  };
}
