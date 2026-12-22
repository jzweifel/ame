# The exit measurement as a command. It reads merged pull requests through `gh api`, and
# handoff notes and verdicts from the KM repo, and prints the counts for one window.
#
# The flake prepends $lint (the trailer lint script) and $handoff (ame-handoff). The trailer
# rules and the verdict rules live in those two tools, so this script only counts.
#
# It calls the gh on PATH, not its own: in a box that is the wrapper that reads the App token.

usage() {
  cat >&2 << 'EOF'
usage: ame-metrics [--repo <owner/name>] [--since <dur>] [--after <time|rev>]
                   [--until <time|rev>] [--prs] [--json]

  --since <dur>        the window ends now and is this long: 14d, 36h, 90m or 2w (default 14d)
  --after <time|rev>   count only what came later: an ISO time, or an ame commit
  --until <time|rev>   count only what came earlier, to repeat an old measurement
  --prs                list each merged PR in the text output
  --json               print one JSON object
Exit 0 when done, 2 for bad arguments, 4 when GitHub fails.
EOF
  exit 2
}
die() {
  echo "ame-metrics: $1" >&2
  exit "${2:-1}"
}

repo="" since=14d after="" until_="" list=false json=false
while (($#)); do
  case $1 in
    --repo | --since | --after | --until)
      [[ $# -ge 2 ]] || usage
      case $1 in
        --repo) repo=$2 ;;
        --since) since=$2 ;;
        --after) after=$2 ;;
        --until) until_=$2 ;;
      esac
      shift 2
      ;;
    --prs)
      list=true
      shift
      ;;
    --json)
      json=true
      shift
      ;;
    *) usage ;;
  esac
done

if [[ -z $repo ]]; then
  repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2> /dev/null) ||
    die "no --repo, and this folder's git remote names no GitHub repo" 2
fi
[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "'$repo' is not owner/name" 2

[[ $since =~ ^([0-9]+)([mhdw])$ ]] || die "--since takes a number and m, h, d or w, such as 14d" 2
case ${BASH_REMATCH[2]} in
  m) span=60 ;;
  h) span=3600 ;;
  d) span=86400 ;;
  w) span=604800 ;;
esac
span=$((10#${BASH_REMATCH[1]} * span))

# Tests fix the clock with AME_METRICS_NOW, in seconds since 1970.
now=${AME_METRICS_NOW:-$(date -u +%s)}
[[ $now =~ ^[0-9]+$ ]] || die "AME_METRICS_NOW is not a number of seconds" 2

# A time or a commit, as seconds since 1970. A commit stands for the time it was committed,
# which for a squash merge on main is when its PR merged.
to_epoch() {
  local flag=$1 value=$2 at
  if [[ $value =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2} ]]; then
    date -u -d "$value" +%s 2> /dev/null || die "$flag: '$value' is not a time" 2
  elif [[ $value =~ ^[0-9a-f]{7,40}$ ]]; then
    at=$(gh api "repos/$repo/commits/$value" --jq .commit.committer.date 2> /dev/null) ||
      die "$flag: GitHub knows no commit $value in $repo" 4
    date -u -d "$at" +%s
  else
    die "$flag takes an ISO time, such as 2026-12-21T00:59Z, or a commit SHA" 2
  fi
}
start=$((now - span))
end=$now
if [[ -n $after ]]; then
  a=$(to_epoch --after "$after") || exit $?
  ((a > start)) && start=$a
fi
if [[ -n $until_ ]]; then
  u=$(to_epoch --until "$until_") || exit $?
  ((u < end)) && end=$u
fi
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
from=$(iso "$start")
to=$(iso "$end")

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Merged PRs in the window. GitHub times are ISO in UTC, so they compare as text.
gh api --paginate "repos/$repo/pulls?state=closed&per_page=100" > "$work/pages" 2> "$work/err" || {
  cat "$work/err" >&2
  die "could not list the pull requests of $repo" 4
}
jq -s --arg from "$from" --arg to "$to" \
  '[add // [] | .[] | select(.merged_at != null and .merged_at > $from and .merged_at <= $to)
    | {number, created_at, merged_at, author: .user.login, app: (.user.type == "Bot"), body: (.body // "")}]
   | sort_by(.number)' "$work/pages" > "$work/prs.json"

# The lint asks for a model's name only on PRs opened after that rule merged, so a repeat of
# an older measurement gives the same numbers.
rule_pr=$(bash "$lint" --model-rule-pr)
rule_from=$(jq -rs --argjson n "$rule_pr" \
  'add // [] | map(select(.number == $n)) | first | .merged_at // empty' "$work/pages")

# One line per PR: what the trailer lint says, and the review time. A person writes
# /review-time at the start of a line, in a PR comment or in the body of a review, such as
# the approval. A bot's doesn't count. The latest one is the PR's review time, so a person
# can correct a value and nothing counts twice.
: > "$work/rows"
while read -r n; do
  jq -r --argjson n "$n" '.[] | select(.number == $n) | .body' "$work/prs.json" > "$work/body"
  if ! gh api --paginate "repos/$repo/pulls/$n/commits" 2> "$work/err" | jq -s 'add // []' > "$work/commits" ||
    ! gh api --paginate "repos/$repo/issues/$n/comments" 2> "$work/err" | jq -s 'add // []' > "$work/comments" ||
    ! gh api --paginate "repos/$repo/pulls/$n/reviews" 2> "$work/err" | jq -s 'add // []' > "$work/reviews"; then
    cat "$work/err" >&2
    die "could not read PR $n" 4
  fi
  lint_args=(--commits "$work/commits" --body "$work/body" --summary)
  opened=$(jq -r --argjson n "$n" '.[] | select(.number == $n) | .created_at // empty' "$work/prs.json")
  if [[ -n $rule_from && $opened > $rule_from ]]; then
    lint_args+=(--require-model)
  fi
  lint_out=$(bash "$lint" "${lint_args[@]}")
  jq -sc --argjson n "$n" --argjson lint "$lint_out" \
    '[add[] | select(.user.type != "Bot")
      | {at: (.submitted_at // .created_at // ""),
         m: ((.body // "") | capture("(^|\\n)\\s*/review-time\\s+(?<m>[0-9]+)\\b") | .m | tonumber)}]
     | sort_by(.at)
     | {number: $n, lint: $lint, review_comments: length, review_minutes: (last | .m)}' \
    "$work/comments" "$work/reviews" >> "$work/rows"
done < <(jq -r '.[].number' "$work/prs.json")

jq -s --slurpfile prs "$work/prs.json" \
  '(map({key: (.number | tostring), value: .}) | from_entries) as $rows
   | [$prs[0][] | del(.body) | . + ($rows[.number | tostring] | {lint, review_comments, review_minutes})
      | .trailers = (.lint.commits > 0 and .lint.bad == 0)
      | .run_record = (.lint.record == "ok")]' "$work/rows" > "$work/merged.json"

# Handoffs in the window, as the verdict log sees them. Its dates are git's, in UTC with an
# offset, so the bounds take that form too. A note with no date counts.
km=${AME_KM_DIR:-${HOME:?}/km}
handoffs=null
if [[ -d $km ]]; then
  hfrom=$(date -u -d "@$start" +%Y-%m-%dT%H:%M:%S+00:00)
  hto=$(date -u -d "@$end" +%Y-%m-%dT%H:%M:%S+00:00)
  if AME_KM_DIR=$km "$handoff" log --json --since "$hfrom" > "$work/log" 2> "$work/err"; then
    handoffs=$(jq -s --arg to "$hto" \
      '[.[] | select(has("summary") | not) | select(.status == "orphan" or (.created // "") <= $to)]
       | map(select(.status != "orphan")) as $notes
       | {notes: ($notes | length),
          with_verdict: ($notes | map(select(.status == "approved" or .status == "rejected")) | length),
          without_verdict: ($notes | map(select(.status == "missing")) | length),
          invalid: ($notes | map(select(.status == "invalid")) | length),
          verdict_files: ([.[].verdicts[]] | length)}' "$work/log")
  else
    echo "ame-metrics: the handoff log failed, so handoffs are not counted:" >&2
    cat "$work/err" >&2
  fi
fi

# A PR counts as an AME run when an App opened it and every commit has the trailers. A
# person's PR can carry trailers too, so the share of any author is printed, but apart.
# A "none (KM off)" line passes the lint, but it links no record, so it is counted apart.
jq --arg repo "$repo" --arg from "$from" --arg to "$to" --arg since "$since" \
  --arg after "$after" --arg until "$until_" --argjson handoffs "$handoffs" \
  'def share($n; $of): if $of == 0 then null else ($n * 1000 / $of | round / 1000) end;
   . as $prs
   | ($prs | map(select(.app and .trailers))) as $ame
   | ($prs | map(select(.trailers))) as $any
   | {repo: $repo,
      window: {from: $from, to: $to, since: $since,
               after: (if $after == "" then null else $after end),
               until: (if $until == "" then null else $until end)},
      merged: ($prs | length),
      trailers: {prs: ($ame | length),
                 share: share($ame | length; $prs | length),
                 any_author: {prs: ($any | length), share: share($any | length; $prs | length)}},
      by_app: ($prs | map(select(.app)) | length),
      run_record: {prs: ($prs | map(select(.run_record)) | length),
                   of_trailered: ($ame | map(select(.run_record)) | length),
                   km_off: ($prs | map(select(.lint.record == "off")) | length)},
      review_time: {comments: ($prs | map(.review_comments) | add // 0),
                    prs: ($prs | map(select(.review_minutes != null)) | length),
                    minutes: ($prs | map(.review_minutes) | add // 0)},
      handoffs: $handoffs,
      prs: [$prs[] | {number, merged_at, author, app, commits: .lint.commits, bad_commits: .lint.bad,
                      trailers, run_record: .lint.record, review_minutes}]}' \
  "$work/merged.json" > "$work/out.json"

if $json; then
  jq -c . "$work/out.json"
  exit 0
fi

jq -r --argjson list "$list" '
  def pct: if . == null then "n/a" else "\(. * 100 | round)%" end;
  def pad($n): .[0:$n] + (" " * ($n - length) // "");
  "AME exit measurement for \(.repo)",
  "Window: \(.window.from) to \(.window.to) (since \(.window.since)"
    + (if .window.after then ", after \(.window.after)" else "" end)
    + (if .window.until then ", until \(.window.until)" else "" end) + ")",
  "",
  "Merged PRs: \(.merged)",
  "  Opened by a GitHub App: \(.by_app)",
  "  Opened by an App, with trailers on every commit: \(.trailers.prs) (\(.trailers.share | pct)). The gate is 10 or more, and 70%.",
  "  Any author, with trailers on every commit: \(.trailers.any_author.prs) (\(.trailers.any_author.share | pct)). Not the gate.",
  "  Body links a run record: \(.run_record.prs), \(.run_record.of_trailered) of them App PRs with trailers. \(.run_record.km_off) more say KM was off, which links nothing.",
  "Review time: \(.review_time.comments) /review-time comments on \(.review_time.prs) PRs, \(.review_time.minutes) minutes, by the latest on each PR",
  (if .handoffs == null then "Handoffs: not counted, no KM repo"
   else "Handoffs: \(.handoffs.notes) notes, \(.handoffs.with_verdict) with a valid verdict, \(.handoffs.without_verdict) without, \(.handoffs.invalid) with only invalid ones. Verdict files: \(.handoffs.verdict_files). The gate is 20 with a verdict." end),
  (if $list and (.prs | length) > 0 then
     "",
     "PR    merged                author                          trailers  run record  review",
     (.prs[] | "\("#\(.number)" | pad(5)) \(.merged_at)  \(.author | pad(30))  \((if .trailers then "yes" else "no" end) + " \(.commits - .bad_commits)/\(.commits)" | pad(8))  \(.run_record | pad(10))  \(.review_minutes // "")")
   else empty end)
' "$work/out.json"
