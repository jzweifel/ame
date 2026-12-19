# Checks ame-km and km-init without a VM: write, refuse, off, sync and adopt.
# Needs ame-km, km-init, git and yq on PATH. Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
export HOME=$root/home
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_NOSYSTEM=1
export AME_KM_RETRY_DELAY=0
# The box that runs this may set its own KM variables.
unset AME_KM_REPO AME_KM_MODE AME_STACK_HASH AME_REV
git config --global init.defaultBranch master

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
# expect <code> <command...>: the command exits with that code.
expect() {
  local want=$1 got=0
  shift
  "$@" || got=$?
  [[ $got == "$want" ]] || fail "'$*' exited $got, not $want"
}

run=0b8a3c1e-1111-4222-8333-444455556666
other=9f00aa00-1111-4222-8333-444455556666

echo "== km-init makes a local KM on main"
km-init "$root/local"
[[ $(git -C "$root/local" symbolic-ref --short HEAD) == main ]] || fail "local KM is not on main"
[[ $(yq .mode "$root/local/.ame-km.yaml") == local ]] || fail "local KM mode"
[[ $(yq .format "$root/local/.ame-km.yaml") == 1 ]] || fail "format"
[[ -f $root/local/templates/run.md && -f $root/local/charters/.gitkeep ]] || fail "template files"
[[ -z $(git -C "$root/local" status --porcelain) ]] || fail "km-init left changes"
[[ $(yq .created.ame "$root/local/.ame-km.yaml") == *-template ]] || fail "created.ame without AME_REV"
AME_REV=abc1234 km-init "$root/withrev" > /dev/null
[[ $(yq .created.ame "$root/withrev/.ame-km.yaml") == abc1234 ]] || fail "created.ame from AME_REV"
expect 1 km-init "$root/local"

echo "== write in local mode commits and never pushes"
export AME_KM_DIR=$root/local AME_RUN=$run
echo "record" | ame-km write "runs/$run.md"
[[ $(git -C "$root/local" log -1 --format=%s) == "Write runs/$run.md" ]] || fail "commit message"
git -C "$root/local" log -1 --format=%B | grep -q "^AME-Run: $run$" || fail "AME-Run trailer"
[[ $(git -C "$root/local" rev-list --count HEAD) == 2 ]] || fail "commit count"
echo "same" | ame-km write "handoffs/32-km-v0/1-$run.md" --message "Hand off"
# A verdict names the handoff's run first, and the run that records it last.
echo "v: 1" | ame-km write "handoffs/32-km-v0/1-$other.verdict-$run.yaml"
echo "report" | ame-km write "reports/32-km-v0/2026-12-18-$run.md"
echo "record" | ame-km write "runs/$run.md"
[[ $(git -C "$root/local" rev-list --count HEAD) == 5 ]] || fail "an unchanged write made a commit"
ame-km status | grep -q "note: local, not backed up" || fail "local status"
ame-km sync

echo "== write refuses paths the run does not own"
expect 3 ame-km write "runs/$other.md" < /dev/null
expect 3 ame-km write "templates/run.md" < /dev/null
expect 3 ame-km write "README.md" < /dev/null
expect 3 ame-km write "charters/32-km-v0.md" < /dev/null
expect 3 ame-km write "runs/../README.md" < /dev/null
expect 3 ame-km write "/etc/runs/$run.md" < /dev/null
expect 3 ame-km write "handoffs/../x/1-$run.md" < /dev/null
expect 3 ame-km write "reports/32/today-$run.md" < /dev/null
expect 3 ame-km write "handoffs/32-km-v0/1-$run.verdict.yaml" < /dev/null
expect 3 ame-km write "handoffs/32-km-v0/1-$run.verdict-$other.yaml" < /dev/null
expect 3 ame-km write "handoffs/32-km-v0/1-$other.md" < /dev/null
expect 3 env -u AME_RUN ame-km write "runs/$run.md" < /dev/null
[[ $(git -C "$root/local" rev-list --count HEAD) == 5 ]] || fail "a refused write made a commit"

echo "== charter-append touches only decisions and open_questions"
cp "$root/local/templates/charter.md" "$root/local/charters/32-km-v0.md"
yq --front-matter=process -i '.id = "32-km-v0" | .goal = "Ship KM v0"' "$root/local/charters/32-km-v0.md"
git -C "$root/local" add charters/32-km-v0.md
git -C "$root/local" commit -q -m "Owner adds a charter"
ame-km charter-append 32-km-v0 decisions "Use one lock per box"
ame-km charter-append 32-km-v0 open_questions "Who writes verdicts?"
[[ $(yq --front-matter=extract '.decisions[0].text' "$root/local/charters/32-km-v0.md") == "Use one lock per box" ]] || fail "decision"
[[ $(yq --front-matter=extract '.decisions[0].by' "$root/local/charters/32-km-v0.md") == "run $run" ]] || fail "decision by"
[[ $(yq --front-matter=extract '.open_questions | length' "$root/local/charters/32-km-v0.md") == 1 ]] || fail "question"
[[ $(yq --front-matter=extract '.goal' "$root/local/charters/32-km-v0.md") == "Ship KM v0" ]] || fail "goal changed"
grep -q "^Notes for people" "$root/local/charters/32-km-v0.md" || fail "charter body lost"
expect 3 ame-km charter-append 32-km-v0 goal "Do something else"
expect 3 ame-km charter-append 32-km-v0 constraints "none"
expect 1 ame-km charter-append 99-none decisions "x"

echo "== charter-new drafts a charter once, and only as a draft"
draft() { yq --front-matter=process ".id = \"$1\" | .status = \"${2:-draft}\" | .goal = \"Draft goal\"" "$root/local/templates/charter.md"; }
draft 47-charter-generator | ame-km charter-new 47-charter-generator
[[ $(yq --front-matter=extract .status "$root/local/charters/47-charter-generator.md") == draft ]] || fail "draft status"
[[ $(git -C "$root/local" log -1 --format=%s) == "Draft charter 47-charter-generator" ]] || fail "draft commit"
git -C "$root/local" log -1 --format=%B | grep -qx "AME-Run: $run" || fail "draft trailer"
expect 3 ame-km charter-new 47-charter-generator < <(draft 47-charter-generator)
expect 3 ame-km charter-new 48-other < <(draft 48-other approved)
expect 3 ame-km charter-new 48-other < <(draft 49-mismatch)
expect 3 ame-km charter-new ../48-x < <(draft ../48-x)
expect 3 ame-km charter-new 48-other <<< "no frontmatter"
[[ ! -e $root/local/charters/48-other.md ]] || fail "a refused charter was written"
ame-km charter-append 47-charter-generator open_questions "Is the goal right?"

echo "== write refuses a repo it can't trust"
echo dirt > "$root/local/stray"
expect 1 ame-km write "runs/$run.md" <<< "again"
expect 1 ame-km status
rm "$root/local/stray"
yq -i '.format = 2' "$root/local/.ame-km.yaml"
git -C "$root/local" commit -q -am "Newer format"
expect 1 ame-km write "runs/$run.md" <<< "again"
{ ame-km status || true; } | grep -q "newer than this ame-km knows" || fail "status names the newer format"
git -C "$root/local" reset -q --hard HEAD~1
expect 1 env AME_KM_DIR="$root/missing" ame-km write "runs/$run.md" <<< "x"

echo "== off mode writes nothing"
before=$(git -C "$root/local" rev-parse HEAD)
for args in "write runs/$run.md" "charter-append 32-km-v0 decisions x" "charter-new 48-x" sync adopt status; do
  # shellcheck disable=SC2086 # split the subcommand and its arguments
  expect 5 env AME_KM_MODE=off ame-km $args <<< "x"
done
[[ $(git -C "$root/local" rev-parse HEAD) == "$before" ]] || fail "off mode wrote"

echo "== git mode pushes, and reports a push it can't make"
git init -q --bare "$root/remote.git"
# An empty repo's clone, as GitHub hands out before the seed.
git clone -q "$root/remote.git" "$root/seed" 2> /dev/null
km-init "$root/seed" --remote "$root/remote.git"
[[ $(git -C "$root/seed" symbolic-ref --short HEAD) == main ]] || fail "seed is not on main"
[[ $(yq .mode "$root/seed/.ame-km.yaml") == git ]] || fail "seed mode"
git -C "$root/seed" push -q -u origin main
git clone -q -b main "$root/remote.git" "$root/box"
export AME_KM_DIR=$root/box
echo "record" | ame-km write "runs/$run.md"
[[ $(git -C "$root/remote.git" rev-list --count main) == 2 ]] || fail "write did not push"
# A second clone writes, so the first must rebase before it pushes.
AME_KM_DIR=$root/seed AME_RUN=$other ame-km write "runs/$other.md" <<< "other"
echo "report" | ame-km write "reports/32-km-v0/2026-12-18-$run.md"
[[ $(git -C "$root/remote.git" rev-list --count main) == 4 ]] || fail "rebase and push"
[[ $(git -C "$root/remote.git" rev-list --merges --count main) == 0 ]] || fail "history is not linear"
ame-km status | grep -q "^last sync: " || fail "last sync"
# A charter that another box drafted first is refused, before this box has pulled it.
draft 50-race | AME_KM_DIR=$root/seed AME_RUN=$other ame-km charter-new 50-race
expect 3 ame-km charter-new 50-race < <(draft 50-race)
mv "$root/remote.git" "$root/away.git"
expect 4 ame-km write "runs/$run.md" <<< "offline"
expect 1 ame-km status
{ ame-km status || true; } | grep -q "^unpushed: 1 commits" || fail "unpushed count"
mv "$root/away.git" "$root/remote.git"
ame-km sync
ame-km status
[[ $(git -C "$root/remote.git" show main:"runs/$run.md") == offline ]] || fail "sync pushed the late commit"

echo "== adopt moves a local KM into an empty repo only"
export AME_KM_DIR=$root/local
expect 1 env AME_KM_REPO="$root/remote.git" ame-km status
expect 3 ame-km adopt "$root/remote.git"
[[ -z $(git -C "$root/local" remote) ]] || fail "a refused adopt left a remote"
git init -q --bare "$root/empty.git"
ame-km adopt "$root/empty.git"
[[ $(yq .mode "$root/local/.ame-km.yaml") == git ]] || fail "adopt mode"
[[ $(git -C "$root/empty.git" rev-parse main) == $(git -C "$root/local" rev-parse HEAD) ]] || fail "adopt pushed"
echo "after" | ame-km write "runs/$run.md"
[[ $(git -C "$root/empty.git" rev-parse main) == $(git -C "$root/local" rev-parse HEAD) ]] || fail "write after adopt"

echo "all km checks passed"
