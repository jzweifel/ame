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
  *"repos/o/r/pulls/7 --jq .body // \"\""*) cat "$FAKE/body.txt" ;;
  *) echo "fake gh: no answer for $args" >&2; exit 1 ;;
esac
EOF
chmod +x bin/gh
export FAKE=$root PATH=$root/bin:$PATH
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

echo "== it always exits 0"
bash "$lint" --repo o/r --pr 8 --post 2> /dev/null || fail "an unknown PR failed the job"
bash "$lint" --repo 'o/r;x' --pr 7 2> /dev/null || fail "a bad repo failed the job"
bash "$lint" --bogus 2> /dev/null || fail "a bad option failed the job"

echo PASS
