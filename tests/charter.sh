# Checks ame-charter without GitHub: the id, the fields from the issue or from flags, that a
# charter is always a draft, and KM off. Needs ame-charter, ame-km, km-init, git, jq and yq
# on PATH. Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
export HOME=$root/home
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_NOSYSTEM=1
unset AME_KM_REPO AME_KM_MODE AME_KM_DIR AME_STACK_HASH
export AME_RUN=0b8a3c1e-1111-4222-8333-444455556666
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

# A fake gh: issues from $FAKE/issue-<n>.json, and a log of edits.
mkdir bin
printf '#!%s\n' "$(command -v bash)" > bin/gh
cat >> bin/gh << 'EOF'
set -euo pipefail
case "$1 $2" in
  "repo view") echo o/r ;;
  "issue view")
    [[ -e $FAKE/issue-$3.json ]] || { echo "no issue $3" >&2; exit 1; }
    cat "$FAKE/issue-$3.json"
    ;;
  "issue edit")
    for ((i = 1; i <= $#; i++)); do
      if [[ ${!i} == --body-file ]]; then j=$((i + 1)); cp "${!j}" "$FAKE/edited-$3.md"; fi
    done
    ;;
  *) echo "fake gh: $*" >&2; exit 1 ;;
esac
EOF
chmod +x bin/gh
export FAKE=$root PATH=$root/bin:$PATH

issue() {
  jq -n --argjson n "$1" --arg title "$2" --arg body "$3" \
    '{number: $n, title: $title, body: $body, author: {login: "someone"}, state: "OPEN"}' > "issue-$1.json"
}
issue 47 "Charter generator (M1 feature 7)" $'Intro.\r\n\r\n## Goal\r\n\r\nDraft charters from issues.\r\nKeep them drafts.\r\n\r\n## Scope\r\n\r\n- Not a constraint\r\n\r\n## Constraints\r\n\r\n- Never approve a charter.\r\n* Never touch ame0.\r\n'
issue 48 "A very long title about many different things that goes on and on" $'## Goal\n\nx", status: approved\n'
issue 49 "No sections" "Just text."

km-init "$HOME/km" > /dev/null
c=$HOME/km/charters

echo "== a charter from the issue's sections, as a draft"
out=$(ame-charter new --issue 47)
[[ $out == "drafted $HOME/km/charters/47-charter-generator.md" ]] || fail "output: $out"
f=$c/47-charter-generator.md
[[ $(fm .id "$f") == 47-charter-generator && $(fm .issue "$f") == "o/r#47" ]] || fail "id and issue"
[[ $(fm .goal "$f") == "Draft charters from issues. Keep them drafts." ]] || fail "goal: $(fm .goal "$f")"
[[ $(yq --front-matter=extract -o=json -I0 .constraints "$f") == '["Never approve a charter.","Never touch ame0."]' ]] || fail "constraints: $(yq --front-matter=extract -o=json -I0 .constraints "$f")"
[[ $(fm .status "$f") == draft && $(fm .phase "$f") == design ]] || fail "status and phase"
grep -q "opened by someone" "$f" || fail "author note"
grep -q "The owner confirms or edits them, then sets status: approved." "$f" || fail "draft note"
git -C "$HOME/km" log -1 --format=%B | grep -qx "AME-Run: $AME_RUN" || fail "trailer"
expect 3 ame-charter new --issue 47

echo "== issue text can't approve a charter, and flags override the issue"
ame-charter new --issue 48 > /dev/null
f=$c/48-a-very-long-title-about-many-different.md
[[ -f $f ]] || fail "long title slug: $(ls "$c")"
[[ $(fm .status "$f") == draft ]] || fail "the issue approved its charter"
[[ $(fm .goal "$f") == 'x", status: approved' ]] || fail "goal text"
ame-charter new --issue 49 --slug mine --goal "My goal" --constraint "One" --constraint "Two" --phase build > /dev/null
f=$c/49-mine.md
[[ $(fm .goal "$f") == "My goal" && $(fm '.constraints | length' "$f") == 2 && $(fm .phase "$f") == build ]] || fail "flags"

echo "== a dry run writes nothing"
issue 50 "Dry" "## Goal\n\nG"
before=$(git -C "$HOME/km" rev-parse HEAD)
ame-charter new --issue 50 --dry-run | grep -qx "status: draft" || fail "dry run output"
[[ $(git -C "$HOME/km" rev-parse HEAD) == "$before" && ! -e $c/50-dry.md ]] || fail "a dry run wrote"

echo "== bad arguments and GitHub failures"
expect 2 ame-charter new --issue x
expect 2 ame-charter new
expect 2 ame-charter new --issue 47 --repo 'o/r;x'
expect 2 ame-charter new --issue 49 --slug 'Bad Slug'
expect 2 ame-charter new --issue 49 --phase 'two words'
expect 4 ame-charter new --issue 404
AME_RUN="" expect 2 ame-charter new --issue 49

echo "== KM off: the draft goes at the end of the issue body"
export AME_KM_MODE=off
out=$(ame-charter new --issue 47)
[[ $out == "drafted the charter in https://github.com/o/r/issues/47" ]] || fail "KM off output: $out"
e=edited-47.md
head -1 "$e" | grep -qx $'Intro.\r' || fail "the owner's text changed"
grep -qx $'\* Never touch ame0.\r' "$e" || fail "the owner's text lost a line"
grep -qx "<!-- ame-charter -->" "$e" && grep -qx "<!-- /ame-charter -->" "$e" || fail "markers"
grep -qx "status: draft" "$e" || fail "draft in the issue"
grep -qx 'id: "47-charter-generator"' "$e" || fail "id in the issue"
grep -qx -- '  - "Never touch ame0."' "$e" || fail "constraints as a list"
jq --rawfile b "$e" '.body = $b' issue-47.json > i && mv i issue-47.json
expect 3 ame-charter new --issue 47

echo PASS
