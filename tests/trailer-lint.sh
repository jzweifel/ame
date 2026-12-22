# Checks ci/trailer-lint.sh without GitHub: each trailer, the run record line, that no PR
# text reaches the comment, and that it makes one comment and then updates it.
# Needs bash, git, jq and the script's path as $1. Runs in an empty scratch directory.
set -euo pipefail

lint=$1
root=$(pwd)

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

run=0b8a3c1e-1111-4222-8333-444455556666
stack=p7z5mnhfsjciw2vj1xa8g2mlgi2brkhr
co="Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
commit() {
  jq -nc --arg sha "$1" --arg msg "$2" --argjson parents "${3:-1}" \
    '{sha: $sha, parents: [range($parents) | {sha: "p"}], commit: {message: $msg}}'
}
{
  commit aaaaaaaaaa11 $'Good\n\nBody <script>alert(1)</script>\n\n'"$co"$'\nAME-Run: '"$run"$'\nAME-Stack: '"$stack"
  commit bbbbbbbbbb22 $'No stack\n\n'"$co"$'\nAME-Run: '"$run"
  commit cccccccccc33 $'Bad run id\n\n'"$co"$'\nAME-Run: run-1\nAME-Stack: '"$stack"
  # Trailer lines in the middle of the message are not trailers.
  commit dddddddddd44 $'Trailers in the text\n\nAME-Run: '"$run"$'\nAME-Stack: '"$stack"$'\n'"$co"$'\n\nA last paragraph.'
  commit eeeeeeeeee55 $'Human co-author\n\nCo-Authored-By: A Person <a@example.com>\nAME-Run: '"$run"$'\nAME-Stack: '"$stack"
  # Entire's commit hook appends its trailer to the same block, after the others.
  commit 1212121212aa $'Entire checkpoint\n\n'"$co"$'\nAME-Run: '"$run"$'\nAME-Stack: '"$stack"$'\nEntire-Checkpoint: 01MA660P01Q71CF2WCX20Y0SRY'
  commit ffffffffff66 'Merge main' 2
} | jq -s . > commits.json

body() { printf '%s\n' "$@" > body.txt; }

echo "== each trailer is checked, and merge commits are skipped"
body "Summary <img src=x onerror=alert(1)>" "" "Run record: $run"
out=$(bash "$lint" --commits commits.json --body body.txt)
row() { grep -F "| \`$1\` |" <<< "$out" || fail "no row for $1"; }
[[ $(row aaaaaaaaaa) == "| \`aaaaaaaaaa\` | ✅ | ✅ | ✅ |" ]] || fail "good commit: $(row aaaaaaaaaa)"
[[ $(row bbbbbbbbbb) == "| \`bbbbbbbbbb\` | ✅ | ✅ | ❌ |" ]] || fail "no stack"
[[ $(row cccccccccc) == "| \`cccccccccc\` | ✅ | ❌ | ✅ |" ]] || fail "bad run id"
[[ $(row dddddddddd) == "| \`dddddddddd\` | ❌ | ❌ | ❌ |" ]] || fail "trailers in the text"
[[ $(row eeeeeeeeee) == "| \`eeeeeeeeee\` | ❌ | ✅ | ✅ |" ]] || fail "human co-author"
[[ $(row 1212121212) == "| \`1212121212\` | ✅ | ✅ | ✅ |" ]] || fail "entire checkpoint: $(row 1212121212)"
if grep -q ffffffffff <<< "$out"; then fail "a merge commit was checked"; fi
grep -qx "4 of 6 commits miss an AME trailer. Commits made in an AME box get them from its git hooks." <<< "$out" || fail "count"
grep -q "^✅ The PR body has a \`Run record:\` line." <<< "$out" || fail "run record"
head -1 <<< "$out" | grep -qx '<!-- ame-trailer-lint -->' || fail "marker"

echo "== no text from the PR reaches the comment"
for s in script img alert Good "No stack" "A last paragraph" Summary; do
  if grep -qF "$s" <<< "$out"; then fail "the comment holds '$s'"; fi
done

echo "== the run record line"
check_body() {
  body "$@"
  bash "$lint" --commits commits.json --body body.txt | grep -E '^(✅|❌) The PR body'
}
[[ $(check_body "Run record: none (KM off)") == ✅* ]] || fail "KM off"
[[ $(check_body "Run record: none (KM off)") == *"links no record."* ]] || fail "KM off is told apart"
[[ $(check_body "Run record: https://github.com/user-a/km/blob/main/runs/$run.md") == ✅* ]] || fail "link"
[[ $(check_body "Run record: none. Some other reason") == *"names no run id"* ]] || fail "unnamed"
[[ $(check_body "No record here") == *"has no \`Run record:\` line"* ]] || fail "missing"
[[ $(check_body "Text" "Run record: $run" "More") == ✅* ]] || fail "a line further down"

echo "== all good"
jq '[.[0]]' commits.json > one.json
body "Run record: $run"
grep -qx "Every commit carries the AME trailers (1 checked)." <<< "$(bash "$lint" --commits one.json --body body.txt)" || fail "all good"
echo '[]' > none.json
grep -qx "No commits to check." <<< "$(bash "$lint" --commits none.json --body body.txt)" || fail "no commits"

echo "== --summary prints the counts as one JSON line"
body "Run record: $run"
[[ $(bash "$lint" --commits commits.json --body body.txt --summary) == '{"commits":6,"bad":4,"record":"ok"}' ]] || fail "summary"
body "No record here"
[[ $(bash "$lint" --commits one.json --body body.txt --summary) == '{"commits":1,"bad":0,"record":"missing"}' ]] || fail "summary, one"
body "Run record: none (KM off)"
[[ $(bash "$lint" --commits one.json --body body.txt --summary) == '{"commits":1,"bad":0,"record":"off"}' ]] || fail "summary, KM off"

echo "== --require-model wants a model's name and version"
for name in "Claude Opus 5.5" "Claude Fable 5" "claude opus 5.5" "Claude Opus 5.5 (1M context)"; do
  commit abc123 "Named"$'\n\n'"Co-Authored-By: $name <noreply@anthropic.com>"$'\nAME-Run: '"$run"$'\nAME-Stack: '"$stack" | jq -s . > named.json
  [[ $(bash "$lint" --commits named.json --body body.txt --require-model --summary) == *'"bad":0,'* ]] || fail "'$name' failed"
done
for name in "Claude" "Claude Code" "Claude Code 2.1" "Claude Opus" "Opus 5.5" "claude-opus-5-5"; do
  commit abc123 "Unnamed"$'\n\n'"Co-Authored-By: $name <noreply@anthropic.com>"$'\nAME-Run: '"$run"$'\nAME-Stack: '"$stack" | jq -s . > unnamed.json
  [[ $(bash "$lint" --commits unnamed.json --body body.txt --require-model --summary) == *'"bad":1,'* ]] || fail "'$name' passed"
  # Without the flag the old rule holds: the address is enough.
  [[ $(bash "$lint" --commits unnamed.json --body body.txt --summary) == *'"bad":0,'* ]] || fail "'$name' failed the old rule"
done
grep -q "must name the model" <<< "$(bash "$lint" --commits unnamed.json --body body.txt --require-model)" || fail "no hint"
if grep -q "must name the model" <<< "$(bash "$lint" --commits unnamed.json --body body.txt)"; then fail "a hint for the old rule"; fi
rule_pr=$(bash "$lint" --model-rule-pr)
[[ $rule_pr =~ ^[0-9]+$ ]] || fail "--model-rule-pr"

echo "== --post makes one comment, then updates it, and leaves others' comments alone"
mkdir bin
# The sandbox has no /usr/bin/env, so the fake names bash by its path.
printf '#!%s\n' "$(command -v bash)" > bin/gh
cat >> bin/gh << 'EOF'
# A fake gh: answers the reads from files in $FAKE, and logs each write.
set -euo pipefail
args="$*"
echo "$args" >> "$FAKE/calls"
case $args in
  *"-X POST repos/o/r/issues/7/comments"*) echo '{}' ;;
  *"-X PATCH repos/o/r/issues/comments/"*) echo '{}' ;;
  *"repos/o/r/pulls/7/commits"*) cat "$FAKE/commits.json" ;;
  *"repos/o/r/issues/7/comments"*) cat "$FAKE/comments.json" ;;
  "api repos/o/r/pulls/7") cat "$FAKE/pr.json" ;;
  "api repos/o/r/pulls/$RULE_PR") cat "$FAKE/rule.json" ;;
  *) echo "fake gh: no answer for $args" >&2; exit 1 ;;
esac
EOF
chmod +x bin/gh
export FAKE=$root RULE_PR=$rule_pr PATH=$root/bin:$PATH
pr_opened() { jq -n --arg at "$1" --rawfile body body.txt '{created_at: $at, body: $body}' > pr.json; }
pr_opened 2026-12-20T00:00:00Z
echo '{"merged_at": null}' > rule.json
cp one.json commits.json
jq -n '[{id: 5, user: {login: "someone"}, body: "<!-- ame-trailer-lint -->\nnot ours"}]' > comments.json
bash "$lint" --repo o/r --pr 7 --post || fail "post exited non-zero"
grep -q -- "-X POST repos/o/r/issues/7/comments -F body=@" calls || fail "no new comment: $(cat calls)"
: > calls
jq -n '[{id: 5, user: {login: "someone"}, body: "<!-- ame-trailer-lint -->"},
        {id: 9, user: {login: "github-actions[bot]"}, body: "<!-- ame-trailer-lint -->\nold"}]' > comments.json
bash "$lint" --repo o/r --pr 7 --post
grep -q -- "-X PATCH repos/o/r/issues/comments/9 " calls || fail "no update: $(cat calls)"
if grep -q -- "-X POST\|comments/5" calls; then fail "a second comment, or someone else's comment changed"; fi

echo "== only a PR opened after the rule merged needs a model's name"
cp unnamed.json commits.json
bad() { bash "$lint" --repo o/r --pr 7 --summary | jq .bad; }
pr_opened 2026-12-25T00:00:00Z
[[ $(bad) == 0 ]] || fail "the rule held before it merged"
echo '{"merged_at": "2026-12-24T00:00:00Z"}' > rule.json
[[ $(bad) == 1 ]] || fail "a new PR passed with no model"
pr_opened 2026-12-23T00:00:00Z
[[ $(bad) == 0 ]] || fail "the rule reached a PR opened before it merged"
rm rule.json
pr_opened 2026-12-25T00:00:00Z
[[ $(bad) == 0 ]] || fail "a repo without the rule's PR"

echo "== it always exits 0"
bash "$lint" --repo o/r --pr 8 --post 2> /dev/null || fail "an unknown PR failed the job"
bash "$lint" --repo 'o/r;x' --pr 7 2> /dev/null || fail "a bad repo failed the job"
bash "$lint" --bogus 2> /dev/null || fail "a bad option failed the job"

echo PASS
