# Run trailers: commits made in a Claude Code session name the run, the stack and the model.
# A Claude Code SessionStart hook writes the session id and model into the session's
# environment, and a git prepare-commit-msg hook turns them into trailers.
{ pkgs }:
{
  sessionStart = pkgs.writeShellApplication {
    name = "ame-session-start";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      input=$(cat)
      run=$(jq -r '.session_id // empty' <<< "$input")
      model=$(jq -r '.model // empty' <<< "$input")
      # Claude Code runs this file before each Bash command of the session.
      if [[ -n ''${CLAUDE_ENV_FILE:-} && -n $run ]]; then
        printf 'export AME_RUN=%q\n' "$run" >> "$CLAUDE_ENV_FILE"
        if [[ -n $model ]]; then
          printf 'export AME_MODEL=%q\n' "$model" >> "$CLAUDE_ENV_FILE"
        fi
      fi
    '';
  };

  prepareCommitMsg = pkgs.writeShellApplication {
    name = "ame-prepare-commit-msg";
    runtimeInputs = with pkgs; [
      git
      gnugrep
    ];
    text = ''
      msg=$1
      # Commits made outside a Claude Code session have no run, so they get no trailers.
      if [[ -z ''${AME_RUN:-} ]]; then
        exit 0
      fi
      args=(--in-place --if-exists addIfDifferent --trailer "AME-Run: $AME_RUN")
      if [[ -n ''${AME_STACK_HASH:-} ]]; then
        args+=(--trailer "AME-Stack: $AME_STACK_HASH")
      fi
      # Claude Code often writes its own co-author line, so add one only when none names a model.
      if ! git interpret-trailers --parse "$msg" | grep -qi '^co-authored-by:.*<noreply@anthropic\.com>$'; then
        args+=(--trailer "Co-Authored-By: ''${AME_MODEL:-Claude} <noreply@anthropic.com>")
      fi
      git interpret-trailers "''${args[@]}" "$msg"
    '';
  };
}
