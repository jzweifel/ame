# Checks run capture without a VM: the record's fields, both redaction passes, the
# fallback to metadata when redaction fails, and KM off.
# Needs ame-run-capture, ame-run-commit-log, ame-km, km-init, git, jq and yq on PATH.
# Runs in an empty scratch directory.
set -euo pipefail

root=$(pwd)
export HOME=$root/home
mkdir -p "$HOME"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
export GIT_CONFIG_NOSYSTEM=1
# The box that runs this may set its own variables.
unset AME_KM_REPO AME_KM_MODE AME_RUN AME_KM_DIR AME_RUN_STATE
export AME_LOGIN=user-a AME_STACK_HASH=0123456789abcdefghijklmnopqrstuv AME_REV=0123456789abcdef0123456789abcdef01234567
export AME_RUN_CAPTURE_FOREGROUND=1 AME_RUN_CAPTURE_INTERVAL=0
git config --global init.defaultBranch main

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
fm() { yq --front-matter=extract "$1" "$2"; }

km-init "$HOME/km" > /dev/null

# Secrets in mounted files, which only the exact match knows.
mkdir "$root/secrets"
kube_secret=kc0Zr8pQ2vLx9TnW4yHs6JbM1eUa
token=ghs'_Q7mR2xK9pL4vN8wT3yH6jB1eU5aZ0cD2fG4h'
cat > "$root/secrets/kubeconfig" << EOF
apiVersion: v1
users:
  - name: admin
    user:
      token: $kube_secret
EOF
printf '%s' "$token" > "$root/secrets/token"
export AME_REDACT_SOURCES=$root/redact-sources
printf '# test\n%s/secrets/*\n' "$root" > "$AME_REDACT_SOURCES"

# Secrets that only gitleaks knows. One says gitleaks:allow, which the scan ignores.
# Every fake secret in this file is split by quotes, so GitHub's push protection doesn't refuse it.
slack=xox'b-123456789012-1234567890123-abcdefghijABCDEFGHIJklmn'
aws=AKIA'IOSFODNN7EXAMPLF'
# gitleaks finds this one only after decoding it, so its whole line goes.
encoded=$(printf %s "$slack" | base64 -w0)

run=0b8a3c1e-1111-4222-8333-444455556666
transcript=$root/transcript.jsonl
line() { jq -nc "$@" >> "$transcript"; }
t=2026-12-18T10:00:00.000Z
line --arg t $t '{type: "user", timestamp: $t, gitBranch: "main", message: {role: "user", content: "Build feature 2"}}'
line --arg t $t '{type: "user", isMeta: true, timestamp: $t, message: {role: "user", content: "META-NOT-IN-RECORD"}}'
line --arg t $t '{type: "assistant", timestamp: $t, message: {model: "claude-test-1", content: [
  {type: "text", text: "Reading the kubeconfig."},
  {type: "tool_use", id: "t1", name: "Bash", input: {command: "cat kubeconfig"}}]}}'
line --arg t $t --rawfile k "$root/secrets/kubeconfig" '{type: "user", timestamp: $t, message: {content: [
  {type: "tool_result", tool_use_id: "t1", content: ($k + "```\n")}]}}'
line --arg t $t --arg tok "$token" '{type: "assistant", timestamp: $t, message: {model: "claude-test-1", content: [
  {type: "tool_use", id: "t2", name: "Bash", input: {command: ("GH_TOKEN=" + $tok + " gh pr create --draft --fill")}}]}}'
line --arg t $t '{type: "user", timestamp: $t, message: {content: [
  {type: "tool_result", tool_use_id: "t2", content: "https://github.com/user-a/ame/pull/36\n"}]}}'
line --arg t $t '{type: "assistant", timestamp: $t, message: {model: "claude-test-1", content: [
  {type: "tool_use", id: "t3", name: "Bash", input: {command: "nix run path:.#smoke -- --context ame-stg"}}]}}'
line --arg t $t '{type: "user", timestamp: $t, message: {content: [{type: "tool_result", tool_use_id: "t3", content: [{type: "text",
  text: "deploying\n{\"result\":\"pass\",\"exit\":0,\"context\":\"ame-stg\",\"identity\":\"stg-a\",\"image\":\"ame-box:abc\",\"claude_code\":{\"want\":\"1\",\"got\":\"1\"},\"seconds\":42}"}]}]}}'
line --arg t 2026-12-18T10:05:00.000Z --arg s "$slack" --arg a "$aws" --arg e "$encoded" '{type: "assistant", timestamp: $t, gitBranch: "35-run-capture", message: {model: "claude-test-1", content: [
  {type: "text", text: ("A token: " + $s + "\nAnd a key: " + $a + " # gitleaks:allow\nEncoded: " + $e)}]}}'
line --arg t $t '{type: "assistant", timestamp: $t, message: {model: "<synthetic>", content: [{type: "text", text: "partial"}]}}'
# A half-written last line, as a session that is still writing leaves.
printf '{"type": "user", "mess' >> "$transcript"

hook() {
  jq -nc --arg e "$1" --arg r "$2" --arg p "$3" --arg reason "${4:-}" \
    '{hook_event_name: $e, session_id: $r, transcript_path: $p} + (if $reason == "" then {} else {reason: $reason} end)' |
    ame-run-capture
}

echo "== a commit in the session is logged for its record"
git init -q "$root/repo"
git -C "$root/repo" checkout -q -b 35-run-capture
git -C "$root/repo" remote add origin "https://x-access-token:$token@github.com/user-a/ame.git"
git config --global hook.log.event post-commit
git config --global hook.log.command ame-run-commit-log
AME_RUN=$run git -C "$root/repo" commit -q --allow-empty -m "Change" --trailer "AME-Stack: $AME_STACK_HASH"
sha=$(git -C "$root/repo" rev-parse HEAD)
# Commits to ~/km are the records themselves, so they stay out.
AME_RUN=$run AME_KM_DIR=$HOME/km ame-km write "reports/x/2026-12-18-$run.md" <<< report
[[ $(wc -l < "$HOME/.local/state/ame/runs/$run/commits") == 1 ]] || fail "the commit log holds a KM commit"

echo "== Stop writes an open record, redacted"
hook Stop "$run" "$transcript"
rec=$HOME/km/runs/$run.md
[[ -f $rec ]] || fail "no record after Stop"
[[ $(git -C "$HOME/km" log -1 --format=%s) == "Record run $run" ]] || fail "record commit"
git -C "$HOME/km" log -1 --format=%B | grep -qx "AME-Run: $run" || fail "record commit trailer"
[[ $(fm .end_reason "$rec") == open ]] || fail "end_reason is not open"
[[ $(fm .ended "$rec") == null ]] || fail "an open record has an end time"
[[ $(fm .run_id "$rec") == "$run" ]] || fail "run_id"
[[ $(fm .identity "$rec") == user-a && $(fm .box "$rec") == box-user-a ]] || fail "identity and box"
[[ $(fm .stack "$rec") == "$AME_STACK_HASH" ]] || fail "stack"
[[ $(fm .ame "$rec") == "$AME_REV" ]] || fail "ame commit"
[[ $(fm .model "$rec") == claude-test-1 ]] || fail "model: $(fm .model "$rec")"
[[ $(fm .started "$rec") == 2026-12-18T10:00:00.000Z ]] || fail "started"
[[ $(fm .charter "$rec") == 35-run-capture ]] || fail "charter: $(fm .charter "$rec")"
[[ $(fm '.prs[0]' "$rec") == https://github.com/user-a/ame/pull/36 ]] || fail "prs"
[[ $(fm '.smoke.result' "$rec") == pass && $(fm '.smoke.exit' "$rec") == 0 ]] || fail "smoke"
[[ $(fm '.commits[0].sha' "$rec") == "$sha" ]] || fail "commits"
[[ $(fm '.commits[0].repo' "$rec") == https://github.com/user-a/ame.git ]] || fail "the commit's repo keeps its credentials"
[[ $(fm '.commits[0].stack' "$rec") == "$AME_STACK_HASH" ]] || fail "the commit's AME-Stack"
[[ $(fm .redaction "$rec") == ok ]] || fail "redaction: $(fm .redaction "$rec")"
[[ $(fm '.redacted.ame-kubeconfig' "$rec") == 1 ]] || fail "kubeconfig count: $(fm .redacted "$rec")"
[[ $(fm '.redacted.ame-token' "$rec") == 1 ]] || fail "token count: $(fm .redacted "$rec")"
[[ $(fm '.redacted.slack-bot-token' "$rec") == 2 ]] || fail "slack count: $(fm .redacted "$rec")"
[[ $(fm '.redacted.aws-access-token' "$rec") == 1 ]] || fail "aws count: $(fm .redacted "$rec")"
[[ $(fm .transcript "$rec") == "$transcript" ]] || fail "transcript path"
for s in "$kube_secret" "$token" "$slack" "$aws" "$encoded" META-NOT-IN-RECORD; do
  if grep -qF -- "$s" "$rec"; then
    fail "the record holds $s"
  fi
done
grep -qF '[REDACTED:ame-kubeconfig]' "$rec" || fail "no kubeconfig marker"
grep -qF '[REDACTED:slack-bot-token]' "$rec" || fail "no gitleaks marker"
grep -q '^## Assistant · 2026-12-18T10:00:00.000Z$' "$rec" || fail "no assistant heading"
grep -q '^\*\*Tool: Bash\*\*$' "$rec" || fail "no tool heading"
grep -qx 'cat kubeconfig' "$rec" || fail "no tool input"
grep -qx '````' "$rec" || fail "a fence that the text could close"

echo "== SessionEnd closes the record, and a later Stop leaves it closed"
hook SessionEnd "$run" "$transcript" prompt_input_exit
[[ $(fm .end_reason "$rec") == prompt_input_exit ]] || fail "end_reason after SessionEnd"
[[ $(fm .ended "$rec") != null ]] || fail "no end time after SessionEnd"
hook Stop "$run" "$transcript"
[[ $(fm .end_reason "$rec") == prompt_input_exit ]] || fail "a Stop reopened the record"

echo "== a redaction failure keeps only metadata"
for how in missing unreadable; do
  r2=$how-0000-4222-8333-444455556666
  if [[ $how == missing ]]; then
    AME_REDACT_SOURCES=$root/none hook SessionEnd "$r2" "$transcript" other
  else
    chmod 000 "$root/secrets/kubeconfig"
    if [[ -r $root/secrets/kubeconfig ]]; then
      echo "skip: root reads any file"
      chmod 644 "$root/secrets/kubeconfig"
      continue
    fi
    hook SessionEnd "$r2" "$transcript" other
    chmod 644 "$root/secrets/kubeconfig"
  fi
  rec2=$HOME/km/runs/$r2.md
  [[ -f $rec2 ]] || fail "$how: no record"
  [[ $(fm .redaction "$rec2") == failed ]] || fail "$how: redaction is not failed"
  [[ -n $(fm .redaction_error "$rec2") ]] || fail "$how: no redaction_error"
  [[ $(fm '.prs[0]' "$rec2") == https://github.com/user-a/ame/pull/36 ]] || fail "$how: metadata"
  grep -q 'redaction failed' "$rec2" || fail "$how: no note in the body"
  for s in "$kube_secret" "$token" "$slack" "$aws" "Build feature 2"; do
    if grep -qF -- "$s" "$rec2"; then
      fail "$how: the record holds $s"
    fi
  done
done

echo "== a missing transcript keeps only metadata"
r3=0c0c0c0c-1111-4222-8333-444455556666
hook SessionEnd "$r3" "$root/nothing.jsonl" other
[[ $(fm .redaction "$HOME/km/runs/$r3.md") == failed ]] || fail "missing transcript"

echo "== the hook runs the capture in the background"
r4=0d0d0d0d-1111-4222-8333-444455556666
AME_RUN_CAPTURE_FOREGROUND="" hook Stop "$r4" "$transcript"
for _ in $(seq 60); do
  [[ -f $HOME/km/runs/$r4.md ]] && break
  sleep 0.5
done
[[ -f $HOME/km/runs/$r4.md ]] || fail "no record from the background worker: $(cat "$HOME/.local/state/ame/runs/$r4/capture.log" 2> /dev/null)"

echo "== the charter the session named wins over its branch"
charter_of() {
  local r=$1 t=$root/$1.jsonl
  shift
  : > "$t"
  for l in "$@"; do
    jq -nc "$l" >> "$t"
  done
  hook Stop "$r" "$t"
  fm .charter "$HOME/km/runs/$r.md"
}
tu() { echo "{type: \"assistant\", gitBranch: \"35-run-capture\", message: {model: \"m\", content: [{type: \"tool_use\", id: \"x\", $1}]}}"; }
got=$(charter_of 1a1a1a1a-1111-4222-8333-444455556666 \
  '{type: "user", gitBranch: "claude/40-prefixed", message: {content: "go"}}')
[[ $got == 40-prefixed ]] || fail "a prefixed branch: $got"
got=$(charter_of 1b1b1b1b-1111-4222-8333-444455556666 \
  "$(tu 'name: "Bash", input: {command: "ame-handoff note 41-named < note.md"}')" \
  "$(tu 'name: "Skill", input: {skill: "resume", args: "42-resumed"}')" \
  "$(tu 'name: "Bash", input: {command: "echo ame-handoff note 9-x/y"}')")
[[ $got == 42-resumed ]] || fail "the last named charter: $got"
got=$(charter_of 1c1c1c1c-1111-4222-8333-444455556666 \
  "$(tu 'name: "Bash", input: {command: "ame-km charter-append 44-appended decisions x"}')" \
  '{type: "user", message: {content: "<command-name>/resume</command-name>\n<command-message>resume</command-message>\n<command-args>43-typed</command-args>"}}')
[[ $got == 43-typed ]] || fail "a typed /resume: $got"
got=$(charter_of 1d1d1d1d-1111-4222-8333-444455556666 \
  "$(tu 'name: "Skill", input: {skill: "km", args: "45-other"}')")
[[ $got == 35-run-capture ]] || fail "another skill named a charter: $got"

echo "== KM off writes nothing"
r5=0e0e0e0e-1111-4222-8333-444455556666
AME_KM_MODE=off hook SessionEnd "$r5" "$transcript" other
[[ ! -e $HOME/km/runs/$r5.md && ! -e $HOME/.local/state/ame/runs/$r5 ]] || fail "KM off wrote something"

echo "== bad hook input never fails the session"
echo 'not json' | ame-run-capture
jq -nc '{hook_event_name: "Stop", session_id: "../x", transcript_path: "/etc/passwd"}' | ame-run-capture
[[ ! -e $HOME/.ame/x ]] || fail "a bad run id made state"

echo "PASS"
