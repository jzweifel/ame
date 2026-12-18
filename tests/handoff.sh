# Checks ame-handoff without a VM: numbering notes, refusing bad notes, what /resume reads,
# and verdict files. Needs ame-handoff, ame-km, km-init, git and yq on PATH.
# Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
export HOME=$root/home
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_NOSYSTEM=1
# The box that runs this may set its own variables.
unset AME_KM_REPO AME_KM_MODE AME_RUN AME_KM_DIR AME_STACK_HASH
git config --global init.defaultBranch main

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
expect() {
  local want=$1 got=0
  shift
  "$@" || got=$?
  [[ $got == "$want" ]] || fail "'$*' exited $got, not $want"
}
fm() { yq --front-matter=extract "$1" "$2"; }

km=$HOME/km
km-init "$km" > /dev/null
charter=42-staging-smoke-test
a=0a0a0a0a-1111-4222-8333-444455556666
b=0b0b0b0b-1111-4222-8333-444455556666
c=0c0c0c0c-1111-4222-8333-444455556666

note() {
  cat << EOF
---
charter: ""
seq: 1
from_run: ""
reason: ${1:-context}
state: ${2:-"Smoke test merged in #29"}
next_move: ${3:-"Run the smoke test on stg-b"}
open_questions: ${4:-[]}
friction:
  - The box VM test takes nine minutes
---
For people.
EOF
}

echo "== a note gets the next number, and the run's own id"
out=$(note | AME_RUN=$a ame-handoff note $charter)
[[ $out == "$km/handoffs/$charter/1-$a.md" ]] || fail "first note path: $out"
f=$km/handoffs/$charter/1-$a.md
[[ $(fm .charter "$f") == "$charter" && $(fm .seq "$f") == 1 && $(fm .from_run "$f") == "$a" ]] || fail "filled fields"
[[ $(fm '.friction[0]' "$f") == "The box VM test takes nine minutes" ]] || fail "friction"
grep -qx "For people." "$f" || fail "the body"
git -C "$km" log -1 --format=%B | grep -qx "AME-Run: $a" || fail "trailer"
# The same run hands off again: it rewrites its note.
note context "Smoke test merged, docs updated" | AME_RUN=$a ame-handoff note $charter > /dev/null
[[ $(fm .state "$f") == "Smoke test merged, docs updated" ]] || fail "rewrite"
[[ $(find "$km/handoffs/$charter" -name '*.md' | wc -l) == 1 ]] || fail "a rewrite made a second note"
out=$(note phase | AME_RUN=$b ame-handoff note $charter)
[[ $out == "$km/handoffs/$charter/2-$b.md" ]] || fail "second note path: $out"

echo "== bad notes are refused"
export AME_RUN=$c
expect 3 ame-handoff note $charter < <(note retry)
expect 3 ame-handoff note $charter < <(note context '""')
expect 3 ame-handoff note $charter < <(note context "done" '""')
expect 3 ame-handoff note $charter < <(note context "done" "next" '"not a list"')
expect 1 ame-handoff note $charter <<< "no frontmatter"
expect 2 ame-handoff note ../etc < <(note)
unset AME_RUN
expect 3 ame-handoff note $charter < <(note)
[[ ! -e $km/handoffs/$charter/3-$c.md ]] || fail "a refused note was written"

echo "== context shows the charter, the latest note and the last three run records"
for i in 1 2 3 4; do
  r=0r0r0r0$i-1111-4222-8333-444455556666
  printf -- '---\nrun_id: %s\ncharter: %s\nstarted: "2026-12-1%sT10:00:00Z"\n---\nbody %s\n' "$r" "$charter" "$i" "$i" |
    AME_RUN=$r ame-km write "runs/$r.md"
done
printf -- '---\ncharter: other\nstarted: "2026-12-19T10:00:00Z"\n---\n' | AME_RUN=$c ame-km write "runs/$c.md"
ctx=$(AME_RUN=$c ame-handoff context $charter)
grep -q "No charter file" <<< "$ctx" || fail "missing charter"
grep -q "begin data: $km/handoffs/$charter/2-$b.md" <<< "$ctx" || fail "latest note"
if grep -q "1-$a.md" <<< "$ctx"; then fail "an older note"; fi
for i in 2 3 4; do
  grep -q "runs/0r0r0r0$i-" <<< "$ctx" || fail "run record $i"
done
if grep -q "runs/0r0r0r01-\|runs/$c\|^body " <<< "$ctx"; then fail "an older run, another charter, or a body"; fi
# A charter file, as the charter generator will write it.
printf -- '---\nid: %s\ngoal: Smoke test\nconstraints: [never ame0]\n---\n' "$charter" > "$km/charters/$charter.md"
git -C "$km" add charters && git -C "$km" commit -q -m charter
ctx=$(ame-handoff context $charter)
grep -q "goal: Smoke test" <<< "$ctx" || fail "charter"
ctx=$(ame-handoff context 7-no-notes)
grep -q "No handoff note found for 7-no-notes." <<< "$ctx" || fail "no note"
grep -q "No run records name 7-no-notes." <<< "$ctx" || fail "no runs"

echo "== verdicts sit beside the note, named by both runs"
export AME_RUN=$c
expect 3 ame-handoff verdict $charter 2 reject
expect 2 ame-handoff verdict $charter 2 maybe
expect 3 ame-handoff verdict $charter 9 approve
out=$(ame-handoff verdict $charter 2 reject --gap 'Missed the failing "box" test: see #40' --gap "Wrong branch")
v=$km/handoffs/$charter/2-$b.verdict-$c.yaml
[[ $out == "$v" ]] || fail "verdict path: $out"
[[ $(yq .verdict "$v") == reject && $(yq .to_run "$v") == "$c" && $(yq .recorded_by "$v") == "$c" ]] || fail "verdict fields"
[[ $(yq .decided_by "$v") == owner && $(yq .at "$v") =~ ^2[0-9-]+T ]] || fail "decided_by and at"
[[ $(yq '.gaps[0]' "$v") == 'Missed the failing "box" test: see #40' && $(yq '.gaps | length' "$v") == 2 ]] || fail "gaps"
# A second resume session keeps its own verdict.
AME_RUN=$a ame-handoff verdict $charter 2 approve > /dev/null
[[ $(yq '.gaps' "$km/handoffs/$charter/2-$b.verdict-$a.yaml") == "[]" ]] || fail "clean approve"
ctx=$(ame-handoff context $charter)
grep -q "begin data: $v" <<< "$ctx" || fail "context shows earlier verdicts"
# Notes still number past verdict files.
out=$(note | ame-handoff note $charter)
[[ $out == "$km/handoffs/$charter/3-$c.md" ]] || fail "third note path: $out"

echo "== KM off"
for args in "note $charter" "context $charter" "verdict $charter 1 approve"; do
  # shellcheck disable=SC2086
  AME_KM_MODE=off expect 5 ame-handoff $args < /dev/null
done

echo PASS
