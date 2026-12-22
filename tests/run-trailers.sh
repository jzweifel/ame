# Checks the prepare-commit-msg hook: where it finds the model, how it names it, and which
# co-author lines it changes. Needs git, jq and the hook's path as $1. Runs in an empty
# scratch directory.
set -euo pipefail

hook=$1
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

export HOME=$PWD GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$PWD/gitconfig
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset CLAUDE_CONFIG_DIR AME_RUN
export AME_STACK_HASH=stack-1
git config --file gitconfig hook.t.event prepare-commit-msg
git config --file gitconfig hook.t.command "$hook"
git init -q repo

projects=$HOME/.claude/projects
mkdir -p "$projects/a" "$projects/b"
said() { jq -nc --arg m "$1" --argjson side "${2:-false}" '{type: "assistant", isSidechain: $side, message: {model: $m}}'; }
transcript() { said "$1" > "$projects/a/run-1.jsonl"; }
commit() { git -C repo commit -q --allow-empty "$@"; }
co() { git -C repo log -1 --format=%B | git interpret-trailers --parse | grep -i '^co-authored-by:' || true; }
is() { [[ $(co) == "$1" ]] || fail "$2: '$(co)', not '$1'"; }
by() { echo "Co-Authored-By: $1 <noreply@anthropic.com>"; }

echo "== a commit outside a session is left alone"
commit -m x -m "$(by "Claude Code")"
is "$(by "Claude Code")" "no run"
if git -C repo log -1 --format=%B | grep -q AME-; then fail "trailers with no run"; fi
export AME_RUN=run-1

echo "== model ids become names"
while IFS='|' read -r id name; do
  transcript "$id"
  commit -m x -m "$(by "Claude Code")"
  is "$(by "$name")" "$id"
done << 'IDS'
claude-opus-5-5|Claude Opus 5.5
claude-opus-5-5[1m]|Claude Opus 5.5
claude-fable-5|Claude Fable 5
claude-haiku-4-5-20251001|Claude Haiku 4.5
claude-opus-4-20250514|Claude Opus 4
us.anthropic.claude-sonnet-5-5-v1:0|Claude Sonnet 5.5
IDS

echo "== generic lines are replaced, and a missing one is added"
transcript claude-opus-5-5
opus=$(by "Claude Opus 5.5")
for old in "$(by Claude)" "$(by "Claude Code")" "co-authored-by: claude code <noreply@anthropic.com>" \
  "$(by Claude)"$'\n'"$(by "Claude Code")"; do
  commit -m x -m "$old"
  is "$opus" "'$old'"
done
commit -m "no co-author"
is "$opus" "no co-author"
git -C repo log -1 --format=%B | grep -qx "AME-Run: run-1" || fail "run"
git -C repo log -1 --format=%B | grep -qx "AME-Stack: stack-1" || fail "stack"
commit -m Subject -m $'Body, first line\nand second' -m "$(by "Claude Code")"
[[ $(git -C repo log -1 --format=%B) == $'Subject\n\nBody, first line\nand second\n\n'"$opus"$'\nAME-Run: run-1\nAME-Stack: stack-1' ]] ||
  fail "the rest of the message changed: $(git -C repo log -1 --format=%B)"

echo "== people, and lines that name a model, stay"
human="Co-Authored-By: Claude Code <claude@example.com>"
commit -m x -m "$human"$'\n'"$(by "Claude Code")"
is "$human"$'\n'"$opus" "a person"
commit -m x -m "$(by "Claude Fable 5.2")"
is "$(by "Claude Fable 5.2")" "another model"
commit -m x -m "$(by "Claude Fable 5.2")"$'\n'"$(by "Claude Code")"
is "$(by "Claude Fable 5.2")" "a named line beside a generic one"

echo "== an amend keeps the first model and adds no line"
commit -m x -m "$(by "Claude Code")"
transcript claude-fable-5-2
commit --amend --no-edit
is "$opus" "amend"
[[ $(git -C repo log -1 --format=%B | grep -c '^AME-Run:') == 1 ]] || fail "amend: a second run"

echo "== a squash of generic commits names the model in the trailer, not in the middle"
squash() {
  local n
  for n in first second; do
    echo "$1" > "repo/$n"
    git -C repo add "$n"
    "${@:2}" git -C repo commit -q -m "$n" -m "$(by "Claude Code")"
  done
  GIT_SEQUENCE_EDITOR="sed -i '2s/pick/squash/'" GIT_EDITOR=true git -C repo rebase -q -i HEAD~2 > rebase.log 2>&1 ||
    fail "$1: the rebase failed: $(cat rebase.log)"
  is "$opus" "$1"
  [[ $(git -C repo log -1 --format=%B | grep -ci '^co-authored-by:') == 1 ]] ||
    fail "$1: a second co-author line: $(git -C repo log -1 --format=%B)"
}
transcript claude-opus-5-5
squash "commits made outside a run" env -u AME_RUN
squash "commits made with no model found" env AME_RUN=run-0

echo "== the last main-session message counts, past noise and a half-written line"
{
  said claude-opus-5-5
  said claude-sonnet-5-5
  said claude-haiku-5-5 true
  said "<synthetic>"
  echo '{"type":"user","message":{"model":"claude-opus-1-1"}}'
  printf '{"type":"assistant","message":{"mod'
} > "$projects/a/run-1.jsonl"
commit -m x -m "$(by "Claude Code")"
is "$(by "Claude Sonnet 5.5")" "the last message"

echo "== the newest transcript of the run counts, and CLAUDE_CONFIG_DIR moves the folder"
transcript claude-opus-5-5
said claude-fable-5-2 > "$projects/b/run-1.jsonl"
touch -d 2026-01-01 "$projects/a/run-1.jsonl"
commit -m x
is "$(by "Claude Fable 5.2")" "newest"
rm "$projects/b/run-1.jsonl"
mkdir -p other/projects/c
said claude-haiku-5-5 > other/projects/c/run-1.jsonl
CLAUDE_CONFIG_DIR=$PWD/other commit -m x
is "$(by "Claude Haiku 5.5")" "CLAUDE_CONFIG_DIR"

echo "== an unknown model never stops a commit, and the line stays generic"
unknown() {
  commit -m "$1" -m "$(by "Claude Code")" || fail "$1: the commit failed"
  is "$(by "Claude Code")" "$1"
  commit -m "$1" || fail "$1: the commit failed"
  is "$(by Claude)" "$1, no co-author"
}
transcript some-other-model
unknown "a model with another name"
echo 'not json' > "$projects/a/run-1.jsonl"
unknown "a broken transcript"
: > "$projects/a/run-1.jsonl"
unknown "an empty transcript"
rm "$projects/a/run-1.jsonl"
unknown "no transcript"

echo PASS
