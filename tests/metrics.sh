# Checks ame-metrics without GitHub: the window and its bounds, the trailer and run record
# counts from the trailer lint, /review-time comments, and the handoff counts from the
# verdict log. Needs ame-metrics, git and jq. Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
fail() {
  echo "FAIL: $*" >&2
  exit 1
}

run=0b8a3c1e-1111-4222-8333-444455556666
good=$'Good\n\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>\nAME-Run: '"$run"$'\nAME-Stack: p7z5mnhfsjciw2vj1xa8g2mlgi2brkhr'

# GitHub's answers, one file per endpoint.
mkdir fake
pr() { jq -nc --argjson n "$1" --arg at "$2" --arg type "$3" --arg body "$4" \
  '{number: $n, merged_at: (if $at == "" then null else $at end), user: {login: "u\($n)", type: $type}, body: $body}'; }
{
  pr 1 2026-12-01T00:00:00Z User "Run record: $run"
  pr 2 2026-12-10T00:00:00Z Bot "Run record: runs/$run.md"
  pr 3 2026-12-15T00:00:00Z Bot "No record"
  pr 4 2026-12-20T12:00:00Z User $'Text\nRun record: none (KM off)'
  pr 5 "" User "Closed without a merge"
} | jq -s . > fake/pulls.json
commits() { jq -n --arg m "$1" '[{sha: "aaaaaaaaaaaa", parents: [{sha: "p"}], commit: {message: $m}}]'; }
commits "$good" > fake/commits-1.json
commits "$good" > fake/commits-2.json
commits $'No trailers' > fake/commits-3.json
commits "$good" > fake/commits-4.json
comment() { jq -nc --arg body "$1" --arg type "$2" --arg at "$3" \
  '{body: $body, user: {type: $type}, created_at: $at}'; }
review() { jq -nc --arg body "$1" --arg type "$2" --arg at "$3" \
  '{body: $body, user: {type: $type}, state: "APPROVED", submitted_at: $at}'; }
echo '[]' > fake/comments-1.json
echo '[]' > fake/reviews-1.json
# #2: the comment and the review add up. The bots' and the quote don't count.
{
  comment "/review-time 12" User 2026-12-09T01:00:00Z
  comment "/review-time 99" Bot 2026-12-09T03:00:00Z
  comment $'> /review-time 50\nLooks good' User 2026-12-09T04:00:00Z
} | jq -s . > fake/comments-2.json
{
  review $'LGTM\n\n/review-time 8' User 2026-12-09T02:00:00Z
  review "/review-time 98" Bot 2026-12-09T05:00:00Z
} | jq -s . > fake/reviews-2.json
# #3: two approvals with a review time, 2 and then 1 minutes, add up to 3.
echo '[]' > fake/comments-3.json
{
  review "" User 2026-12-14T00:00:00Z
  review "/review-time 2" User 2026-12-14T01:00:00Z
  review "/review-time 1" User 2026-12-14T02:00:00Z
} | jq -s . > fake/reviews-3.json
# #4: a comment later than the review adds up too.
comment $'/review-time 5\nquick one' User 2026-12-20T11:00:00Z | jq -s . > fake/comments-4.json
review "/review-time 7" User 2026-12-20T10:00:00Z | jq -s . > fake/reviews-4.json

mkdir bin
# The sandbox has no /usr/bin/env, so the fake names bash by its path.
printf '#!%s\n' "$(command -v bash)" > bin/gh
cat >> bin/gh << 'EOF'
set -euo pipefail
[[ $1 == api ]] || exit 1
shift
[[ $1 == --paginate ]] && shift
case $1 in
  "repos/o/r/pulls?state=closed&per_page=100") cat "$FAKE/pulls.json" ;;
  repos/o/r/pulls/*/commits) n=${1#repos/o/r/pulls/}; cat "$FAKE/commits-${n%/commits}.json" ;;
  repos/o/r/issues/*/comments) n=${1#repos/o/r/issues/}; cat "$FAKE/comments-${n%/comments}.json" ;;
  repos/o/r/pulls/*/reviews) n=${1#repos/o/r/pulls/}; cat "$FAKE/reviews-${n%/reviews}.json" ;;
  repos/o/r/commits/abc1234) echo 2026-12-16T00:00:00Z ;;
  *) echo "fake gh: no answer for $1" >&2; exit 1 ;;
esac
EOF
chmod +x bin/gh
export PATH=$root/bin:$PATH FAKE=$root/fake

# A KM repo: one note with a valid verdict on 2026-12-10, one without on 2026-12-18.
km=$root/km
mkdir -p "$km/handoffs/9-x"
git -C "$km" init -q
note() {
  printf -- '---\ncharter: "9-x"\nseq: %s\nreason: phase\n---\n' "$1" > "$km/handoffs/9-x/$1-$2.md"
  git -C "$km" add "handoffs/9-x/$1-$2.md"
  GIT_COMMITTER_DATE=$3 GIT_AUTHOR_DATE=$3 git -C "$km" -c user.name=t -c user.email=t@t commit -qm note
}
note 1 1111aaaa-0000-0000-0000-000000000001 2026-12-10T00:00:00Z
resume=2222bbbb-0000-0000-0000-000000000002
printf 'verdict: approve\ngaps: []\nto_run: %s\ndecided_by: owner\nrecorded_by: %s\nat: "2026-12-10T01:00:00Z"\n' \
  "$resume" "$resume" > "$km/handoffs/9-x/1-1111aaaa-0000-0000-0000-000000000001.verdict-$resume.yaml"
note 2 3333cccc-0000-0000-0000-000000000003 2026-12-18T00:00:00Z
export AME_KM_DIR=$km

export AME_METRICS_NOW=1797811200 # 2026-12-21T00:00:00Z
m() { ame-metrics --repo o/r --json "$@"; }
is() { [[ $(jq -c "$2" <<< "$1") == "$3" ]] || fail "$4: $2 is $(jq -c "$2" <<< "$1"), not $3"; }

echo "== the default window is the last 14 days"
out=$(m)
is "$out" .window '{"from":"2026-12-07T00:00:00Z","to":"2026-12-21T00:00:00Z","since":"14d","after":null,"until":null}' window
is "$out" '[.prs[].number]' '[2,3,4]' "merged PRs"
# #4 has trailers, but a person opened it, so only the any-author figure counts it.
is "$out" .trailers '{"prs":1,"share":0.333,"any_author":{"prs":2,"share":0.667}}' trailers
is "$out" .by_app 2 "by the App"
# #4 says "none (KM off)": the lint passes it, but it links no record.
is "$out" .run_record '{"prs":1,"of_trailered":1,"km_off":1}' "run record"
is "$out" '.prs[2].run_record' '"off"' "a KM off PR"
# Six by people, in comments and reviews: 12 + 8, 2 + 1 and 5 + 7 minutes.
is "$out" .review_time '{"comments":6,"prs":3,"minutes":35}' "review time, bots don't count"
is "$out" '[.prs[].review_minutes]' '[20,3,12]' "the review times on each PR add up"
is "$(m --since 30d)" '.prs[0].review_minutes' null "a PR with no review time"
is "$out" .handoffs '{"notes":2,"with_verdict":1,"without_verdict":1,"invalid":0,"verdict_files":1}' handoffs
is "$out" '.prs[1]' '{"number":3,"merged_at":"2026-12-15T00:00:00Z","author":"u3","app":true,"commits":1,"bad_commits":1,"trailers":false,"run_record":"missing","review_minutes":3}' "one PR"

echo "== --since"
is "$(m --since 30d)" '[.prs[].number]' '[1,2,3,4]' "30d"
is "$(m --since 2h)" '.merged' 0 "2h"
is "$(m --since 2h)" '.trailers.share' null "no merges, no share"

echo "== --after a time or a commit"
out=$(m --after 2026-12-12T00:00Z)
is "$out" '[.prs[].number]' '[3,4]' "after a time"
is "$out" .review_time '{"comments":4,"prs":2,"minutes":15}' "review time after"
is "$out" .handoffs.notes 1 "handoffs after"
is "$out" .handoffs.with_verdict 0 "verdicts after"
is "$(m --after abc1234)" '[.prs[].number]' '[4]' "after a commit"
# An --after before the --since bound doesn't widen the window.
is "$(m --after 2026-11-01T00:00Z)" '[.prs[].number]' '[2,3,4]' "after is a lower bound only"

echo "== --until repeats an old measurement"
out=$(m --until 2026-12-16T00:00Z)
is "$out" '[.prs[].number]' '[2,3]' "until"
is "$out" .handoffs '{"notes":1,"with_verdict":1,"without_verdict":0,"invalid":0,"verdict_files":1}' "handoffs until"

echo "== a generic co-author line fails only a PR opened after the model rule merged"
cp fake/pulls.json fake/pulls.old
cp fake/commits-2.json fake/commits-2.old
commits "${good/Claude Opus 5.5/Claude Code}" > fake/commits-2.json
with_rule() {
  jq --argjson n "$(bash "$TRAILER_LINT" --model-rule-pr)" --arg rule "$1" --arg opened "$2" \
    'map(if .number == 2 then .created_at = $opened else . end)
     + [{number: $n, created_at: "2026-11-01T00:00:00Z", merged_at: $rule, user: {login: "r", type: "User"}, body: ""}]' \
    fake/pulls.old > fake/pulls.json
}
with_rule 2026-12-05T00:00:00Z 2026-12-04T00:00:00Z
is "$(m)" '.prs[0] | [.number, .trailers]' '[2,true]' "opened before the rule"
with_rule 2026-12-05T00:00:00Z 2026-12-06T00:00:00Z
is "$(m)" '.prs[0] | [.number, .trailers]' '[2,false]' "opened after the rule"
mv fake/pulls.old fake/pulls.json
mv fake/commits-2.old fake/commits-2.json

echo "== no KM repo"
is "$(AME_KM_DIR=$root/none m)" .handoffs null "no KM"

echo "== the text output"
out=$(ame-metrics --repo o/r --prs)
grep -qx "Merged PRs: 3" <<< "$out" || fail "text: merged"
grep -q "Opened by an App, with trailers on every commit: 1 (33%). The gate" <<< "$out" || fail "text: trailers"
grep -q "Any author, with trailers on every commit: 2 (67%). Not the gate." <<< "$out" || fail "text: any author"
grep -q "Body links a run record: 1, 1 of them App PRs with trailers. 1 more say KM was off" <<< "$out" || fail "text: run record"
grep -qx "Review time: 6 /review-time comments on 3 PRs, 35 minutes in all" <<< "$out" || fail "text: review time"
grep -q "^Handoffs: 2 notes, 1 with a valid verdict" <<< "$out" || fail "text: handoffs"
grep -Eq '^#3 +2026-12-15T00:00:00Z +u3 +no 0/1 +missing +3$' <<< "$out" || fail "text: PR row"

echo "== bad arguments"
for args in "--since 14" "--since 3y" "--after yesterday" "--repo nope" "--bogus"; do
  rc=0
  # shellcheck disable=SC2086 # each case is several words
  ame-metrics --repo o/r $args > /dev/null 2>&1 || rc=$?
  [[ $rc == 2 ]] || fail "'$args' exits $rc, not 2"
done

echo "PASS"
