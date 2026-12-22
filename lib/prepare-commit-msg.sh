# Adds the run, stack and model trailers to a commit made in a Claude Code session.
#
# Claude Code signs commits as "Claude Code" and tells the agent not to write its model, so
# this hook puts the model's name in that line. The name comes from the session transcript,
# because each assistant message there records the model that served it, also after the
# model changes in the middle of a session.

msg=$1
# Commits made outside a Claude Code session have no run, so they get no trailers.
if [[ -z ${AME_RUN:-} ]]; then
  exit 0
fi

# Prints the session's current model as "Claude <Model>", or nothing when it can't tell.
model_name() {
  local f transcript="" id
  # The folder is named after the directory the session started in, so search them all.
  for f in "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"/projects/*/"$AME_RUN.jsonl"; do
    if [[ -r $f && (-z $transcript || $f -nt $transcript) ]]; then
      transcript=$f
    fi
  done
  [[ -n $transcript ]] || return 0
  # Read from the end, and skip lines that aren't whole JSON: Claude Code may be writing one.
  # Messages that Claude Code makes itself have the model "<synthetic>".
  id=$(tac "$transcript" 2> /dev/null | jq -nRr 'first(inputs | fromjson? | objects
    | select(.type == "assistant" and .isSidechain != true)
    | .message.model? | strings | select(contains("claude-")))' 2> /dev/null) || true
  # claude-opus-5-5 is "Claude Opus 5.5". A date or another suffix is not part of the name.
  sed -nE '
    s/^.*claude-([a-z]+)-([0-9]{1,2})-([0-9]{1,2})([^0-9].*)?$/Claude \u\1 \2.\3/p; t
    s/^.*claude-([a-z]+)-([0-9]{1,2})([^0-9].*)?$/Claude \u\1 \2/p' <<< "$id"
}

# An unknown model never stops a commit: the line stays generic, and the trailer lint flags it.
name=$(model_name) || name=""

generic='^co-authored-by:[[:space:]]*claude( code)?[[:space:]]*<noreply@anthropic[.]com>[[:space:]]*$'
named='^co-authored-by:[[:space:]]*claude [a-z]+ [0-9].*<noreply@anthropic[.]com>[[:space:]]*$'
code='^co-authored-by:[[:space:]]*claude code '
any='^co-authored-by:.*<noreply@anthropic[.]com>[[:space:]]*$'

trailers=$(git interpret-trailers --parse "$msg")
has() { grep -Eqi "$1" <<< "$trailers"; }

if has "$generic"; then
  line=""
  # A line that already names a model stays, so an amend or a squash keeps the original
  # model and only loses the generic line beside it.
  if grep -Ei "$named" <<< "$trailers" | grep -Eqiv "$code"; then
    rewrite=true
  elif [[ -n $name ]]; then
    rewrite=true line="Co-Authored-By: $name <noreply@anthropic.com>"
  else
    rewrite=false
  fi
  # The last generic line becomes $line, and any others go. A squash joins whole messages, so
  # earlier ones can sit in the middle, where git doesn't read them as trailers. awk reads the
  # message twice: once to find the last one, once to print.
  if $rewrite && new=$(awk -v generic="$generic" -v line="$line" '
    tolower($0) ~ generic {
      if (NR == FNR) last = FNR
      else if (FNR == last && line != "") print line
      next
    }
    NR > FNR' "$msg" "$msg"); then
    printf '%s\n' "$new" > "$msg"
  fi
fi

args=(--in-place --if-exists addIfDifferent --trailer "AME-Run: $AME_RUN")
if [[ -n ${AME_STACK_HASH:-} ]]; then
  args+=(--trailer "AME-Stack: $AME_STACK_HASH")
fi
if ! has "$any"; then
  args+=(--trailer "Co-Authored-By: ${name:-Claude} <noreply@anthropic.com>")
fi
git interpret-trailers "${args[@]}" "$msg"
