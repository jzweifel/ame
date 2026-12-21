#!/usr/bin/env bash
# Trailer lint: checks that each commit of a pull request names its AME run, its stack and
# the model that co-wrote it, and that the PR body links its run record. It writes one
# comment on the PR and updates it on later runs. It never blocks a merge: every path ends
# in exit 0.
#
# The comment shows only short SHAs and fixed text, never words from a commit message or
# the PR body, so a PR can't put its own text into the comment.
#
# usage: trailer-lint.sh --repo <owner/name> --pr <number> [--post | --summary]
#        trailer-lint.sh --commits <file> --body <file> [--summary]
#
# The first form reads the PR through `gh api`. Without --post it prints the comment.
# The second form reads saved API output, for tests and the metrics app: the commits as the
# pulls/<n>/commits endpoint returns them, and the body as plain text.
#
# --summary prints one JSON line in place of the comment, so other tools count with these
# rules, not a copy of them: {"commits": <checked>, "bad": <missing a trailer>,
# "record": "ok" | "off" | "unnamed" | "missing"}. "off" is a line that says KM was off: it
# passes, but it links no record.
set -uo pipefail

marker='<!-- ame-trailer-lint -->'
uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

repo="" pr="" post=false summary=false commits_file="" body_file=""
while (($#)); do
  case $1 in
    --repo) repo=${2:-}; shift 2 ;;
    --pr) pr=${2:-}; shift 2 ;;
    --post) post=true; shift ;;
    --summary) summary=true; shift ;;
    --commits) commits_file=${2:-}; shift 2 ;;
    --body) body_file=${2:-}; shift 2 ;;
    *) echo "trailer-lint: unknown option $1" >&2; exit 0 ;;
  esac
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [[ -n $repo ]]; then
  if [[ ! $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ || ! $pr =~ ^[0-9]+$ ]]; then
    echo "trailer-lint: --repo takes owner/name and --pr a number" >&2
    exit 0
  fi
  if ! gh api --paginate "repos/$repo/pulls/$pr/commits" | jq -s 'add // []' > "$work/commits.json" ||
    ! gh api "repos/$repo/pulls/$pr" --jq '.body // ""' > "$work/body.txt"; then
    echo "trailer-lint: could not read PR $pr" >&2
    exit 0
  fi
  commits_file=$work/commits.json
  body_file=$work/body.txt
fi
if [[ ! -r $commits_file || ! -r $body_file ]]; then
  echo "trailer-lint: give --repo and --pr, or --commits and --body" >&2
  exit 0
fi

mark() { if [[ $1 == yes ]]; then echo "✅"; else echo "❌"; fi; }

# One row per commit: short SHA, then a mark for each trailer. Merge commits carry no run.
rows="" bad=0 total=0
while IFS=$'\t' read -r sha parents; do
  [[ $sha =~ ^[0-9a-f]+$ ]] || continue
  if ((parents > 1)); then
    continue
  fi
  total=$((total + 1))
  jq -r --arg sha "$sha" '.[] | select(.sha == $sha) | .commit.message' "$commits_file" > "$work/msg"
  trailers=$(git interpret-trailers --parse < "$work/msg" 2> /dev/null || true)
  co=no run=no stack=no
  grep -Eiq '^co-authored-by: .+<noreply@anthropic\.com>$' <<< "$trailers" && co=yes
  grep -Eq "^AME-Run: $uuid$" <<< "$trailers" && run=yes
  grep -Eq '^AME-Stack: [0-9a-z]{32}$' <<< "$trailers" && stack=yes
  if [[ $co$run$stack != yesyesyes ]]; then
    bad=$((bad + 1))
  fi
  rows+="| \`${sha:0:10}\` | $(mark $co) | $(mark $run) | $(mark $stack) |"$'\n'
done < <(jq -r '.[] | [.sha, (.parents | length)] | @tsv' "$commits_file" 2> /dev/null)

# The run record line: a run id, a link to runs/<id>.md, or "none (KM off)". A box with no
# KM has no record to link, so that line passes, but it is told apart from a real link.
record=missing
if line=$(grep -m 1 -E '^[[:space:]]*Run record:' "$body_file"); then
  if grep -Eq "Run record:.*$uuid" <<< "$line"; then
    record=ok
  elif grep -Eq 'Run record:.*none \(KM off\)' <<< "$line"; then
    record=off
  else
    record=unnamed
  fi
fi

if $summary; then
  jq -nc --argjson commits "$total" --argjson bad "$bad" --arg record "$record" \
    '{commits: $commits, bad: $bad, record: $record}'
  exit 0
fi

{
  echo "$marker"
  echo "### AME trailer lint"
  echo
  if ((total == 0)); then
    echo "No commits to check."
  else
    echo "| Commit | Co-Authored-By (model) | AME-Run | AME-Stack |"
    echo "|---|---|---|---|"
    printf '%s' "$rows"
    echo
    if ((bad == 0)); then
      echo "Every commit carries the AME trailers ($total checked)."
    else
      echo "$bad of $total commits miss an AME trailer. Commits made in an AME box get them from its git hooks."
    fi
  fi
  echo
  case $record in
    ok) echo "✅ The PR body has a \`Run record:\` line." ;;
    off) echo "✅ The PR body has a \`Run record:\` line. It says KM was off, so it links no record." ;;
    unnamed) echo "❌ The PR body's \`Run record:\` line names no run id. Write the run id, or \`Run record: none (KM off)\`." ;;
    missing) echo "❌ The PR body has no \`Run record:\` line. Add one with the run id, or \`Run record: none (KM off)\`." ;;
  esac
  echo
  echo "This check never blocks a merge. A PR with all trailers and a run record counts toward the M1 exit measurement."
} > "$work/comment.md"

if ! $post; then
  cat "$work/comment.md"
  exit 0
fi

# Update the lint's own comment if there is one, else make it. Only comments that the
# Actions bot wrote count, so a comment with the marker from someone else is left alone.
me=${TRAILER_LINT_AUTHOR:-github-actions[bot]}
id=$(gh api --paginate "repos/$repo/issues/$pr/comments" |
  jq -rs --arg marker "$marker" --arg me "$me" \
    'add // [] | map(select((.body | startswith($marker)) and .user.login == $me)) | first | .id // empty' 2> /dev/null)
if [[ -n $id ]]; then
  gh api -X PATCH "repos/$repo/issues/comments/$id" -F "body=@$work/comment.md" > /dev/null ||
    echo "trailer-lint: could not update comment $id" >&2
else
  gh api -X POST "repos/$repo/issues/$pr/comments" -F "body=@$work/comment.md" > /dev/null ||
    echo "trailer-lint: could not comment on PR $pr" >&2
fi
exit 0
