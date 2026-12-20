# Run capture: each Claude Code session leaves a record at ~/km/runs/<run-id>.md, written
# through ame-km. The record holds the run's facts in frontmatter and the redacted
# transcript as its body.
#
# Two hooks call `ame-run-capture`. SessionEnd writes the final record. A session that the
# person stops stays open for hours and fires no SessionEnd, so Stop also writes the record,
# at most once per interval, and marks it `end_reason: open`.
#
# Redaction runs before anything reaches ~/km: first an exact match of every value in the
# files that /etc/ame/redact-sources lists, then gitleaks, offline. If any step fails, the
# record keeps only its facts and says `redaction: failed`. The transcript is never written
# unredacted.
{
  pkgs,
  # ame-km from ./km.nix.
  ameKm,
}:
let
  inherit (pkgs) lib;

  capture = pkgs.writeShellApplication {
    name = "ame-run-capture";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gitleaks
      gnused
      jq
      util-linux
      yq-go
    ];
    text = ''
      self=$(realpath "$0")
      home=''${HOME:?}
      # Not under ~/.ame, which root owns for the box's host keys.
      state_root=''${AME_RUN_STATE:-$home/.local/state/ame/runs}
      km=''${AME_KM_DIR:-$home/km}
      interval=''${AME_RUN_CAPTURE_INTERVAL:-300}
      sources=''${AME_REDACT_SOURCES:-/etc/ame/redact-sources}
      id_re='^[A-Za-z0-9][A-Za-z0-9-]*$'

      log() { echo "ame-run-capture: $(date -u +%Y-%m-%dT%H:%M:%SZ) $*" >&2; }

      # Workers run apart from the session, so Claude Code never waits for a capture and
      # a capture outlives the session's process.
      spawn() {
        if [[ ''${AME_RUN_CAPTURE_FOREGROUND:-} == 1 ]]; then
          "$self" "$@"
        else
          setsid "$self" "$@" < /dev/null >> "$state/capture.log" 2>&1 &
        fi
      }

      hook() {
        local input event run transcript reason
        input=$(cat)
        jq -e "type == \"object\"" <<< "$input" > /dev/null 2>&1 || return 0
        if [[ ''${AME_KM_MODE:-} == off ]]; then
          return 0
        fi
        event=$(jq -r '.hook_event_name // empty' <<< "$input")
        run=$(jq -r '.session_id // empty' <<< "$input")
        transcript=$(jq -r '.transcript_path // empty' <<< "$input")
        reason=$(jq -r '.reason // "other"' <<< "$input")
        [[ $run =~ $id_re ]] || return 0
        state=$state_root/$run
        mkdir -p "$state" || return 1
        chmod 700 "$state_root" "$state" || return 1
        if [[ -n $transcript ]]; then
          printf '%s\n' "$transcript" > "$state/transcript" || return 1
        fi
        case $event in
          SessionEnd)
            [[ $reason =~ ^[a-z_]+$ ]] || reason=other
            touch "$state/ended"
            spawn end "$run" "$reason"
            ;;
          Stop)
            [[ ! -e $state/ended ]] || return 0
            touch "$state/dirty"
            spawn stop "$run"
            ;;
        esac
      }

      # Captures while turns keep ending, at most once per interval. A Stop that comes while
      # a worker sleeps leaves it to that worker. The wait covers a worker that is exiting.
      worker_stop() {
        local run=$1 last now wait
        state=$state_root/$run
        exec 8>> "$state/pending.lock"
        flock -w 10 8 || return 0
        while [[ -e $state/dirty ]]; do
          last=$(cat "$state/last-capture" 2> /dev/null || echo 0)
          now=$(date +%s)
          wait=$((last + interval - now))
          if ((wait > 0)); then
            sleep "$wait"
          fi
          rm -f "$state/dirty"
          capture "$run" open || log "capture of $run failed"
        done
      }

      worker_end() {
        local run=$1 reason=$2
        state=$state_root/$run
        capture "$run" "$reason"
      }

      # Fills redacted.md and counts.json in $work from body.md, or sets redact_error and
      # returns 1. The error is one of a few fixed sentences, so it can't carry a secret.
      redact() {
        redact_error=""
        if [[ ! -r $sources ]]; then
          redact_error="the list of secret files is missing"
          return 1
        fi
        : > "$work/values.jsonl"
        local line f rule
        while IFS= read -r line || [[ -n $line ]]; do
          line=''${line%%#*}
          line=$(xargs <<< "$line")
          [[ -n $line ]] || continue
          shopt -s nullglob
          # shellcheck disable=SC2206 # each line is a glob
          local files=($line)
          shopt -u nullglob
          for f in "''${files[@]}"; do
            [[ -f $f ]] || continue
            if [[ ! -r $f ]]; then
              redact_error="a secret file is not readable"
              return 1
            fi
            rule=ame-$(basename "$f" | sed 's/[^A-Za-z0-9._-]/-/g; s/^[.-]*//')
            if ! jq -Rs -c --arg step values --arg rule "$rule" -f ${./redact.jq} "$f" >> "$work/values.jsonl"; then
              redact_error="a secret file could not be read"
              return 1
            fi
          done
        done < "$sources"
        if ! jq -s 'add // []' "$work/values.jsonl" > "$work/values.json"; then
          redact_error="the secret values could not be read"
          return 1
        fi

        if ! jq -Rs --arg step exact --slurpfile values "$work/values.json" -f ${./redact.jq} "$work/body.md" > "$work/exact.json"; then
          redact_error="the exact match failed"
          return 1
        fi

        # gitleaks reads its config and ignore files from the environment and from the
        # scanned folder, and skips lines that say gitleaks:allow. A transcript can hold
        # any text, so the scan runs on its own folder with none of those.
        local scan=$work/scan empty=$work/empty
        mkdir -p "$scan" "$empty"
        jq -j .text "$work/exact.json" > "$scan/record.md"
        gl() {
          (cd "$empty" && env -u GITLEAKS_CONFIG -u GITLEAKS_CONFIG_TOML \
            gitleaks dir --no-banner --no-color --log-level error --exit-code 0 \
            --ignore-gitleaks-allow --gitleaks-ignore-path "$empty" \
            --report-format json --report-path "$1" "$scan/record.md")
        }
        if ! gl "$work/found.json" || ! jq -e 'type == "array"' "$work/found.json" > /dev/null; then
          redact_error="gitleaks failed"
          return 1
        fi
        if ! jq -Rs --arg step gitleaks --slurpfile report "$work/found.json" -f ${./redact.jq} "$scan/record.md" > "$work/leaks.json"; then
          redact_error="replacing what gitleaks found failed"
          return 1
        fi
        jq -j .text "$work/leaks.json" > "$scan/record.md"
        # What gitleaks finds after the replacements, it couldn't be replaced.
        if ! gl "$work/again.json" || ! jq -e 'length == 0' "$work/again.json" > /dev/null; then
          redact_error="gitleaks still finds secrets after redaction"
          return 1
        fi
        if ! jq -s '[.[].counts | to_entries[]] | group_by(.key) | map({key: .[0].key, value: (map(.value) | add)}) | from_entries' \
          "$work/exact.json" "$work/leaks.json" > "$work/counts.json"; then
          redact_error="the redaction counts could not be made"
          return 1
        fi
        cp "$scan/record.md" "$work/redacted.md"
      }

      capture() {
        local run=$1 end_reason=$2 transcript="" ended=""
        exec 7>> "$state/capture.lock"
        flock 7
        # A late Stop worker must not reopen a record that SessionEnd closed.
        if [[ $end_reason == open && -e $state/ended ]]; then
          exec 7>&-
          return 0
        fi
        if [[ ''${AME_KM_MODE:-} == off ]]; then
          exec 7>&-
          return 0
        fi

        work=$(mktemp -d)
        chmod 700 "$work"

        transcript=$(cat "$state/transcript" 2> /dev/null || true)
        if [[ -n $transcript && -r $transcript ]]; then
          jq -nR '[inputs | fromjson? // empty]' < "$transcript" > "$work/entries.json"
        else
          echo '[]' > "$work/entries.json"
        fi
        jq --arg part meta -f ${./run-capture.jq} "$work/entries.json" > "$work/meta.json" ||
          echo '{}' > "$work/meta.json"
        if [[ $end_reason != open ]]; then
          ended=$(date -u +%Y-%m-%dT%H:%M:%SZ)
        fi

        # Commits that the post-commit hook logged for this run, one per line:
        # sha, repo, branch, AME-Stack.
        jq -nR '[inputs | split("\t") | select(length >= 4)
                 | {sha: .[0], repo: .[1], branch: .[2], stack: .[3]}
                 | select(.sha | test("^[0-9a-f]{40,64}$"))
                 | .repo |= (sub("://[^/@]*@"; "://") | if test("^[A-Za-z0-9._:/@~+-]+$") then . else "" end)
                 | .branch |= (if test("^[A-Za-z0-9._/-]+$") then . else "" end)
                 | .stack |= (if test("^[a-z0-9]+$") then . else "" end)]
                | unique_by(.sha)' < <(cat "$state/commits" 2> /dev/null || true) > "$work/commits.json"

        local charters="[]"
        if [[ -d $km/charters ]]; then
          charters=$(find "$km/charters" -maxdepth 1 -name '*.md' -printf '%f\n' | sed 's/\.md$//' | jq -nR '[inputs]')
        fi

        local status=ok
        if [[ -z $transcript || ! -r $transcript ]]; then
          status=failed
          redact_error="the transcript is missing"
        else
          jq -r --arg part body -f ${./run-capture.jq} "$work/entries.json" > "$work/body.md" || {
            status=failed
            redact_error="the transcript could not be rendered"
          }
          if [[ $status == ok ]] && ! redact; then
            status=failed
          fi
        fi
        if [[ $status == ok ]]; then
          counts=$(cat "$work/counts.json")
        else
          counts='{}'
          printf 'The transcript is not in this record, because redaction failed: %s. It stays in the box, under ~/.claude/projects.\n' "$redact_error" > "$work/redacted.md"
        fi

        # The charter is the last one that the session named to the charter tools. Without
        # one, it is the last branch of the run that names a charter in ~/km, or that looks
        # like a charter id, <issue>-<slug>. A prefix such as claude/ doesn't count.
        jq -n \
          --arg run "$run" \
          --arg login "''${AME_LOGIN:-}" \
          --arg stack "''${AME_STACK_HASH:-}" \
          --arg rev "''${AME_REV:-}" \
          --arg end_reason "$end_reason" \
          --arg ended "$ended" \
          --arg status "$status" \
          --arg error "''${redact_error:-}" \
          --arg transcript "$transcript" \
          --argjson counts "$counts" \
          --argjson charters "$charters" \
          --slurpfile meta "$work/meta.json" \
          --slurpfile commits "$work/commits.json" '
            def safe($re): if type == "string" and test($re) then . else "" end;
            def charter_id: select(type == "string" and test("^[0-9]+-[a-z0-9][a-z0-9-]*$"));
            $meta[0] as $m
            | ([$commits[0][].branch] + [$m.branch // empty] | map(select(. != "")) | reverse) as $branches
            | {
                run_id: $run,
                identity: ($login | safe("^[a-z0-9-]+$")),
                box: ($login | safe("^[a-z0-9-]+$") | if . == "" then "" else "box-\(.)" end),
                charter: (
                  ([$m.charters // [] | .[] | charter_id] | last)
                  // first($branches[] | sub("^.*/"; "") | select(. as $b | ($charters | index($b)) or test("^[0-9]+-[a-z0-9][a-z0-9-]*$")))
                  // ""
                ),
                stack: ($stack | safe("^[a-z0-9]+$")),
                ame: ($rev | safe("^[0-9a-f]{7,64}(-dirty)?$")),
                model: ($m.models // [] | join(", ")),
                started: ($m.started // null),
                ended: (if $ended == "" then null else $ended end),
                end_reason: $end_reason,
                commits: [$commits[0][] | del(.branch)],
                prs: ($m.prs // []),
                smoke: ($m.smoke // null),
                redaction: $status
              }
            + (if $status == "ok" then {redacted: $counts} else {redaction_error: $error} end)
            + {transcript: ($transcript | safe("^[A-Za-z0-9._/ -]+$"))}
          ' > "$work/front.json"

        {
          echo ---
          yq -p json -o yaml . "$work/front.json"
          echo ---
          cat "$work/redacted.md"
        } > "$work/record.md"

        local rc=0
        AME_RUN=$run ${lib.getExe ameKm} write "runs/$run.md" --message "Record run $run" < "$work/record.md" || rc=$?
        case $rc in
          0 | 4) date +%s > "$state/last-capture" ;;
          *) log "ame-km write for $run exited $rc" ;;
        esac
        rm -rf "$work"
        exec 7>&-
      }

      work=""
      trap 'if [[ -n $work ]]; then rm -rf "$work"; fi' EXIT

      case ''${1:-hook} in
        hook)
          # A hook that fails must never block the session, so errors end here.
          hook || log "the hook failed"
          exit 0
          ;;
        stop) worker_stop "$2" ;;
        end) worker_end "$2" "$3" ;;
        *)
          echo "usage: ame-run-capture [hook|stop <run>|end <run> <reason>]" >&2
          exit 2
          ;;
      esac
    '';
  };

  # A git post-commit hook. It logs each commit made in a Claude Code session, so the run
  # record can list them even after the worktree is gone. Commits to ~/km are the records
  # themselves, so they stay out.
  commitLog = pkgs.writeShellApplication {
    name = "ame-run-commit-log";
    runtimeInputs = with pkgs; [
      coreutils
      git
    ];
    text = ''
      run=''${AME_RUN:-}
      [[ $run =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || exit 0
      # With KM off there is no run record to list them in.
      [[ ''${AME_KM_MODE:-} != off ]] || exit 0
      top=$(git rev-parse --show-toplevel 2> /dev/null) || exit 0
      km=''${AME_KM_DIR:-''${HOME:?}/km}
      if [[ -d $km && $(realpath "$top") == $(realpath "$km") ]]; then
        exit 0
      fi
      repo=$(git remote get-url origin 2> /dev/null || echo "$top")
      dir=''${AME_RUN_STATE:-$HOME/.local/state/ame/runs}/$run
      mkdir -p "$dir" || exit 0
      printf '%s\t%s\t%s\t%s\n' \
        "$(git rev-parse HEAD)" "$repo" "$(git branch --show-current)" \
        "$(git log -1 --format='%(trailers:key=AME-Stack,valueonly,separator=)')" >> "$dir/commits"
      exit 0
    '';
  };
in
{
  inherit capture commitLog;
}
