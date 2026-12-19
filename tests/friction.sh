# Checks ame-friction without GitHub: titles, dedup, untrusted text, secrets, limits and
# failures. Needs ame-friction, jq and yq on PATH. Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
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

export AME_RUN=0b8a3c1e-1111-4222-8333-444455556666 AME_LOGIN=user-a
# Every fake secret in this file is split by quotes, so GitHub's push protection doesn't refuse it.
token=ghs'_Q7mR2xK9pL4vN8wT3yH6jB1eU5aZ0cD2fG4h'
slack=xox'b-123456789012-1234567890123-abcdefghijABCDEFGHIJklmn'
mkdir secrets
printf '%s' "$token" > secrets/token
export AME_REDACT_SOURCES=$root/sources
echo "$root/secrets/*" > "$AME_REDACT_SOURCES"

# A fake gh: open issues from $FAKE/issues.json, and a log of every call.
mkdir bin
printf '#!%s\n' "$(command -v bash)" > bin/gh
cat >> bin/gh << 'EOF'
set -euo pipefail
printf '%s\0' "$@" >> "$FAKE/calls"
printf '\n' >> "$FAKE/calls"
[[ ! -e $FAKE/down ]] || { echo "gh: network down" >&2; exit 1; }
for ((i = 1; i <= $#; i++)); do
  if [[ ${!i} == --body-file ]]; then j=$((i + 1)); cp "${!j}" "$FAKE/last-body"; fi
done
case "$1 $2" in
  "auth token") echo ghs_fake ;;
  "repo view") echo o/r ;;
  "issue list") cat "$FAKE/issues.json" ;;
  "label create") exit 1 ;;
  "issue create") echo "https://github.com/o/r/issues/50" ;;
  "issue comment") echo "https://github.com/o/r/issues/$3#issuecomment-1" ;;
  *) echo "fake gh: $*" >&2; exit 1 ;;
esac
EOF
chmod +x bin/gh
export FAKE=$root PATH=$root/bin:$PATH
echo '[{"number": 12, "title": "Friction: The box VM test takes nine minutes", "url": "u"}]' > issues.json
calls() { tr '\0' ' ' < calls; }

echo "== a new item becomes an issue with the label, the run and the charter"
out=$(ame-friction --repo o/r --charter 44-friction-issues "Remote Control asks to trust each folder")
[[ $out == "filed https://github.com/o/r/issues/50" ]] || fail "output: $out"
grep -q "^issue create -R o/r --title Friction: Remote Control asks to trust each folder --label friction --body-file " <<< "$(calls)" || fail "create call: $(calls)"
grep -qx '<!-- ame-friction -->' last-body || fail "marker"
grep -qF "| Run | \`$AME_RUN\` |" last-body || fail "run id"
grep -qF '| Charter | `44-friction-issues`, #44 |' last-body || fail "charter link"
grep -qF '| Box | `box-user-a` |' last-body || fail "box"

echo "== the same friction again comments on the open issue"
: > calls
out=$(ame-friction --repo o/r "  the box VM   test takes nine minutes ")
[[ $out == "commented on https://github.com/o/r/issues/12#issuecomment-1" ]] || fail "dedup: $out"
grep -q "^issue comment 12 -R o/r --body-file " <<< "$(calls)" || fail "comment call"
grep -q "^Seen again.$" last-body || fail "seen again"

echo "== text from the run stays in a fence, and the title is plain"
: > calls
evil=$'Close #1 @someone <img src=x onerror=alert(1)>\n````\n# Heading\n```'
ame-friction --repo o/r "$evil" > /dev/null
fence=$(grep -m 1 '^`\{3,\}text$' last-body) || fail "no fence"
[[ $fence == '`````text' ]] || fail "the fence is not longer than the text's: $fence"
awk -v f="${fence%text}" '$0 == f "text" { inside = 1; next } $0 == f { inside = 0 } !inside && /@someone|<img|# Heading/ { bad = 1 } END { exit bad }' last-body ||
  fail "run text outside the fence"
grep -qF -- "--title Friction: Close #1 @someone <img src=x onerror=alert(1)> --label" <<< "$(calls)" || fail "title: $(calls)"
long=$(printf 'word %.0s' $(seq 40))
ame-friction --repo o/r "$long" > /dev/null
title=$(calls | grep -o 'Friction: word[^-]*\.\.\.' | tail -n 1)
((${#title} <= 90)) || fail "long title: ${#title}"

echo "== secrets are refused"
expect 3 ame-friction --repo o/r "The token $token leaked"
expect 3 ame-friction --repo o/r "Slack said $slack"
: > calls
expect 3 ame-friction --repo o/r "Fine item" "Bad $slack item"
grep -c "^issue create" <<< "$(calls)" | grep -qx 1 || fail "the clean item was not filed"

echo "== a handoff note's friction list"
cat > note.md << 'EOF'
---
charter: 37-handoff-resume
seq: 1
from_run: x
friction:
  - Builder took ten minutes
  - |
    Two lines
    of text
---
EOF
: > calls
ame-friction --repo o/r --from-note note.md > /dev/null
[[ $(grep -c "^issue create" <<< "$(calls)") == 2 ]] || fail "note items"
grep -qF -- "--title Friction: Two lines of text --label" <<< "$(calls)" || fail "a multi-line item: $(calls)"
grep -qF '`37-handoff-resume`, #37' last-body || fail "the note's charter"

echo "== limits and failures"
many=()
for i in $(seq 11); do many+=("item $i"); done
expect 3 ame-friction --repo o/r "${many[@]}"
expect 2 ame-friction --repo 'o/r;x' "x"
expect 2 ame-friction --repo o/r --charter '../x' "x"
expect 1 ame-friction --repo o/r
AME_RUN="" expect 2 ame-friction --repo o/r "x"
[[ $(ame-friction "x") == "filed https://github.com/o/r/issues/50" ]] || fail "repo from gh repo view"
: > calls
[[ $(ame-friction --repo o/r --dry-run "New thing" "The box VM test takes nine minutes") == $'would file: Friction: New thing\nwould comment on #12: Friction: The box VM test takes nine minutes' ]] ||
  fail "dry run"
if grep -q "^issue create\|^issue comment\|^label" <<< "$(calls)"; then fail "a dry run wrote"; fi
touch down
expect 4 ame-friction --repo o/r "x"
[[ $(ame-friction --repo o/r --dry-run "x") == "would file: Friction: x" ]] || fail "a dry run without GitHub"

echo PASS
