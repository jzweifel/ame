#!/usr/bin/env bash
# Spike K-S1: two writers call `ame-km write` in a loop at the same time, then we count
# what reached the remote. Usage: k-s1-km-writers.sh <scratch-dir> [seconds] [shared|two-clones]
# Needs ame-km, km-init and git on PATH.
set -euo pipefail
root=$1
seconds=${2:-60}
layout=${3:-shared}
rm -rf "$root"
mkdir -p "$root/home"
export HOME=$root/home GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=spike GIT_AUTHOR_EMAIL=spike@example.com
export GIT_COMMITTER_NAME=spike GIT_COMMITTER_EMAIL=spike@example.com
unset AME_KM_REPO AME_KM_MODE AME_STACK_HASH

branch=main
git init -q --bare -b "$branch" "$root/remote.git"
km-init "$root/seed" --remote "$root/remote.git" > /dev/null
git -C "$root/seed" push -q -u origin "$branch"
git clone -q -b "$branch" "$root/remote.git" "$root/km-a"
if [[ $layout == two-clones ]]; then
  git clone -q -b "$branch" "$root/remote.git" "$root/km-b"
else
  ln -s "$root/km-a" "$root/km-b"
fi

runs=(aaaaaaaa-0000-4000-8000-000000000001 bbbbbbbb-0000-4000-8000-000000000002)
writer() {
  local name=$1 run=$2 dir=$3 end=$((SECONDS + seconds)) n=0 code
  local ok=0 unpushed=0 other=0
  : > "$root/$name.err"
  while ((SECONDS < end)); do
    n=$((n + 1))
    code=0
    printf 'write %s by %s\n' "$n" "$run" |
      AME_KM_DIR=$dir AME_RUN=$run AME_KM_RETRY_DELAY=1 ame-km write "handoffs/k-s1/$n-$run.md" > /dev/null 2>> "$root/$name.err" || code=$?
    case $code in
      0) ok=$((ok + 1)) ;;
      4) unpushed=$((unpushed + 1)) ;;
      *) other=$((other + 1)) ;;
    esac
  done
  echo "$name attempted=$n ok=$ok unpushed=$unpushed failed=$other" > "$root/$name.result"
}

writer a "${runs[0]}" "$root/km-a" &
writer b "${runs[1]}" "$root/km-b" &
wait
# Commits that stayed local reach the remote on the next sync, as SessionStart would do.
for d in "$root/km-a" "$root/km-b"; do AME_KM_DIR=$d ame-km sync || echo "sync of $d failed"; done

cat "$root/a.result" "$root/b.result"
for i in 0 1; do
  run=${runs[$i]}
  files=$(git -C "$root/remote.git" ls-tree --name-only "$branch" handoffs/k-s1/ | grep -c -- "-$run.md$" || true)
  commits=$(git -C "$root/remote.git" log --format=%B "$branch" | grep -c "^AME-Run: $run$" || true)
  echo "remote run=$run files=$files commits=$commits"
done
echo "remote total commits=$(git -C "$root/remote.git" rev-list --count "$branch") merges=$(git -C "$root/remote.git" rev-list --merges --count "$branch")"
echo "stderr lines: a=$(wc -l < "$root/a.err") b=$(wc -l < "$root/b.err")"
for d in "$root/km-a" "$root/km-b"; do
  echo "$d: dirty=$(git -C "$d" status --porcelain | wc -l) unpushed=$(cat "$d/.git/ame-km-unpushed" 2> /dev/null | wc -l)"
done
