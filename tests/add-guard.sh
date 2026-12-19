# Usage: add-guard.sh <guard>. Feeds the bulk-add guard commands it must refuse and commands it must allow.
set -euo pipefail
guard=$1
run() { jq -n --arg c "$1" '{tool_input: {command: $c}}' | "$guard" 2> /dev/null; }
fail=0
refused=(
  "git add -A"
  "git add --all"
  "git add ."
  "git add ./"
  "git add :/"
  "git add -- ."
  "git add ':(top)'"
  "git add -Av"
  "git add -vA"
  "git add -f ."
  "git add --no-ignore-removal"
  "git stage -A"
  "git -C /work/ame add -A"
  "git -C '/my dir' add ."
  "git --git-dir=/r/.git --work-tree=/r add ."
  "git --git-dir /r/.git add -A"
  "git -c core.quotepath=off add -A"
  "git --no-pager -C r add --all"
  "/usr/bin/git add ."
  "cd r && git add -A && git commit -m wip"
  "git status; git add ."
  "true || git add :/"
  "echo hi | git add -A"
  "(cd r; git add .)"
  "bash -c 'git -C r add -A'"
  "sh -ec \"cd r && git add .\""
  "eval 'git add .'"
  "x=\$(git add -A)"
  $'git status\ngit add .'
  $'cat > f <<EOF\nhello\nEOF\ngit add -A'
)
allowed=(
  "git add lib/foo.nix"
  "git add ./lib/foo.nix"
  "git add lib/ docs/x.md"
  "git add -p lib/foo.nix"
  "git add -u"
  "git -C r add lib/foo.nix docs/bar.md"
  "git add -- -odd-name"
  "git status"
  "git commit -m 'stage by name, not git add .'"
  "gh pr create --draft --body 'refuses git add -A; allows git add <file>'"
  $'gh pr create --body-file - <<\'EOF\'\nRefuses `git add -A` and git add .\nIt doesn\'t refuse files.\nEOF'
  "echo git add ."
  "grep -n 'git add -A' docs/process.md"
  "nix flake check path:."
)
for c in "${refused[@]}"; do
  if run "$c"; then echo "FAIL: allowed: $c"; fail=1; fi
done
for c in "${allowed[@]}"; do
  run "$c" || { echo "FAIL: refused: $c"; fail=1; }
done
# The refusal tells the agent what to do instead.
msg=$(jq -n '{tool_input: {command: "git add -A"}}' | "$guard" 2>&1 >/dev/null || true)
grep -q "Stage files by name" <<< "$msg" || { echo "FAIL: message"; fail=1; }
exit $fail
