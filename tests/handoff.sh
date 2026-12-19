# Checks ame-handoff without a VM: numbering notes, refusing bad notes, what /resume reads,
# verdict files and the verdict log. Needs ame-handoff, ame-km, km-init, git, jq and yq on PATH.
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

echo "== the verdict log lists, counts and checks verdicts"
d=0d0d0d0d-1111-4222-8333-444455556666
e=0e0e0e0e-1111-4222-8333-444455556666
log=9-verdict-log
note | AME_RUN=$a ame-handoff note $log > /dev/null
note | AME_RUN=$b ame-handoff note $log > /dev/null
note | AME_RUN=$c ame-handoff note $log > /dev/null
note | AME_RUN=$d ame-handoff note $log > /dev/null
AME_RUN=$b ame-handoff verdict $log 1 approve > /dev/null
AME_RUN=$c ame-handoff verdict $log 2 reject --gap "Missed the test" > /dev/null
# Written by hand, as only raw git can: a reject without a gap, named for another run, and a
# verdict whose note doesn't exist.
printf 'verdict: reject\ngaps: []\nto_run: %s\ndecided_by: owner\nrecorded_by: %s\nat: "2026-12-18T10:00:00Z"\n' "$a" "$a" \
  > "$km/handoffs/$log/4-$d.verdict-$e.yaml"
printf 'verdict: approve\ngaps: []\nto_run: %s\ndecided_by: owner\nrecorded_by: %s\nat: "2026-12-18T10:00:00Z"\n' "$e" "$e" \
  > "$km/handoffs/$log/7-$a.verdict-$e.yaml"
git -C "$km" add handoffs && git -C "$km" commit -q -m "by hand"

out=$(ame-handoff log --charter $log)
grep -qx "$log 1 $a approved reason=context" <<< "$out" || fail "approved line: $out"
grep -qx "$log 2 $b rejected reason=context gaps=1" <<< "$out" || fail "rejected line"
grep -qx "$log 3 $c missing reason=context" <<< "$out" || fail "missing line"
grep -qx "$log 4 $d invalid reason=context" <<< "$out" || fail "invalid line"
grep -q "a reject names no gap; to_run is not the run in the file name" <<< "$out" || fail "problems"
grep -qx "$log 7 $a orphan" <<< "$out" || fail "orphan line"
grep -qx "handoffs: 4" <<< "$out" || fail "handoff count"
grep -qx "with a valid verdict: 2 (approved 1, rejected 1)" <<< "$out" || fail "logged count"
grep -qx "without a verdict: 1" <<< "$out" || fail "missing count"
grep -qx "invalid verdicts: 1" <<< "$out" || fail "invalid count"
grep -qx "verdicts without a note: 1" <<< "$out" || fail "orphan count"
expect 1 ame-handoff log --charter $log --check
json=$(ame-handoff log --charter $log --json)
[[ $(jq -s 'last.summary | [.handoffs, .logged, .missing] | join(" ")' -r <<< "$json") == "4 2 1" ]] || fail "json summary"
[[ $(jq -s -r '.[1].verdicts[0].gaps[0]' <<< "$json") == "Missed the test" ]] || fail "json gaps"
[[ $(jq -s -r '.[0].created' <<< "$json") =~ ^2[0-9]{3}-[0-9]{2}-[0-9]{2}T ]] || fail "created"
# The earlier sections' charter has notes 1 to 3. Only note 2 has verdicts.
grep -qx "handoffs: 3" <<< "$(ame-handoff log --charter $charter)" || fail "other charter"
grep -qx "handoffs: 7" <<< "$(ame-handoff log)" || fail "all charters"
grep -qx "handoffs: 0" <<< "$(ame-handoff log --since 2999-01-01)" || fail "since"
expect 2 ame-handoff log --since yesterday
AME_RUN=$c ame-handoff verdict $charter 1 approve > /dev/null
AME_RUN=$a ame-handoff verdict $charter 3 approve > /dev/null
ame-handoff log --charter $charter --check > /dev/null || fail "a complete log fails the check"

echo "== KM off"
for args in "note $charter" "context $charter" "verdict $charter 1 approve" "log"; do
  # shellcheck disable=SC2086
  AME_KM_MODE=off expect 5 ame-handoff $args < /dev/null
done

echo PASS
