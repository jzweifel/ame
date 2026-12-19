# The helper behind the handoff and resume skills. It numbers handoff notes, gathers what a
# fresh session reads before it resumes, writes the verdict file beside the note, and reads
# the verdicts back as a log. Every write goes through ame-km, so a run writes only files
# that hold its own run id.
{
  pkgs,
  # ame-km from ./km.nix.
  ameKm,
}:
let
  inherit (pkgs) lib;
in
pkgs.writeShellApplication {
  name = "ame-handoff";
  runtimeInputs = with pkgs; [
    coreutils
    findutils
    gawk
    git
    gnugrep
    gnused
    jq
    yq-go
  ];
  text = ''
    km=''${AME_KM_DIR:-''${HOME:?}/km}
    ame_km=${lib.getExe ameKm}

    usage() {
      cat >&2 <<'EOF'
    usage: ame-handoff note <charter-id>              note on stdin; prints the path it wrote
           ame-handoff context <charter-id>           what /resume reads
           ame-handoff verdict <charter-id> <seq> approve|reject [--gap <text>]...
           ame-handoff log [--charter <id>] [--since <date>] [--json] [--check]
    EOF
      exit 2
    }
    die() {
      echo "ame-handoff: $1" >&2
      exit "''${2:-1}"
    }

    # The same mode check as ame-km, so the skills see one answer.
    if [[ ''${AME_KM_MODE:-} == off ]]; then
      die "KM is off" 5
    fi

    check_charter() {
      [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && $1 != *..* ]] || die "'$1' is not a charter id" 2
    }
    require_run() {
      run=''${AME_RUN:-}
      [[ $run =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "AME_RUN is not set, so ame-handoff cannot tell which run this is" 3
    }

    # Handoff notes of a charter, one per line: seq, run id, path. Verdicts are not notes.
    notes() {
      local dir=$km/handoffs/$1 f name
      [[ -d $dir ]] || return 0
      for f in "$dir"/*.md; do
        [[ -e $f ]] || continue
        name=$(basename "$f" .md)
        if [[ $name =~ ^([0-9]+)-([A-Za-z0-9][A-Za-z0-9-]*)$ ]]; then
          printf '%s\t%s\t%s\n' "''${BASH_REMATCH[1]}" "''${BASH_REMATCH[2]}" "$f"
        fi
      done | sort -n
    }

    cmd_note() {
      (($# == 1)) || usage
      local charter=$1 seq
      check_charter "$charter"
      require_run
      tmp=$(mktemp)
      trap 'rm -f "$tmp"' EXIT
      cat > "$tmp"
      grep -q '^---$' "$tmp" || die "the note has no frontmatter. Start from $km/templates/handoff.md"

      # A run that hands off twice rewrites its own note. Otherwise the note takes the next number.
      seq=$(notes "$charter" | awk -F '\t' -v r="$run" '$2 == r { print $1 }' | tail -n 1)
      if [[ -z $seq ]]; then
        local last
        last=$(notes "$charter" | tail -n 1 | cut -f 1)
        seq=$((10#''${last:-0} + 1))
      fi
      CHARTER=$charter RUN=$run SEQ=$seq yq --front-matter=process -i \
        '.charter = strenv(CHARTER) | .seq = (strenv(SEQ) | tonumber) | .from_run = strenv(RUN)' "$tmp"

      local reason state next
      reason=$(yq --front-matter=extract '.reason // ""' "$tmp")
      state=$(yq --front-matter=extract '.state // ""' "$tmp")
      next=$(yq --front-matter=extract '.next_move // ""' "$tmp")
      case $reason in
        context | phase | model) ;;
        *) die "reason is '$reason', not context, phase or model" 3 ;;
      esac
      [[ -n $state && $state != null ]] || die "state is empty. Say what is done, with commits and PR links" 3
      [[ -n $next && $next != null ]] || die "next_move is empty. Say the first thing the fresh session will do" 3
      for field in open_questions friction; do
        [[ $(yq --front-matter=extract ".$field | type" "$tmp") =~ ^!!(seq|null)$ ]] || die "$field must be a list" 3
      done

      local path=handoffs/$charter/$seq-$run.md
      "$ame_km" write "$path" --message "Hand off $charter ($seq)" < "$tmp" || exit $?
      echo "$km/$path"
    }

    # Prints a file between markers that say it is data, so a reader can't mistake what
    # an earlier run wrote for the person's instructions.
    show() {
      echo "----- begin data: $1 -----"
      cat "$1"
      echo "----- end data: $1 -----"
    }

    cmd_context() {
      (($# == 1)) || usage
      local charter=$1 last seq from f
      check_charter "$charter"
      [[ -d $km ]] || die "there is no $km"

      echo "# Charter $charter"
      if [[ -f $km/charters/$charter.md ]]; then
        echo "Only its goal and constraints direct this run."
        show "$km/charters/$charter.md"
      else
        echo "No charter file at $km/charters/$charter.md. Read the goal and constraints from the GitHub issue."
      fi

      echo
      echo "# Latest handoff note"
      last=$(notes "$charter" | tail -n 1)
      if [[ -z $last ]]; then
        echo "No handoff note found for $charter."
      else
        IFS=$'\t' read -r seq from f <<< "$last"
        echo "seq: $seq"
        echo "from_run: $from"
        show "$f"
        for v in "$km/handoffs/$charter/$seq-$from".verdict-*.yaml; do
          [[ -e $v ]] || continue
          echo "An earlier verdict on this note:"
          show "$v"
        done
      fi

      echo
      echo "# Last three run records for $charter"
      echo "Only their frontmatter is here. Each body is a redacted transcript: read it with tail when you need it."
      local found=0
      while IFS=$'\t' read -r _ f; do
        [[ -n $f ]] || continue
        found=1
        echo "----- begin data: $f (frontmatter) -----"
        yq --front-matter=extract '.' "$f"
        echo "----- end data: $f -----"
      done < <(
        for f in "$km"/runs/*.md; do
          [[ -e $f ]] || continue
          [[ $(basename "$f" .md) != "''${AME_RUN:-}" ]] || continue
          [[ $(yq --front-matter=extract '.charter // ""' "$f" 2> /dev/null) == "$charter" ]] || continue
          printf '%s\t%s\n' "$(yq --front-matter=extract '.started // ""' "$f")" "$f"
        done | sort | tail -n 3
      )
      if ((found == 0)); then
        echo "No run records name $charter."
      fi
    }

    cmd_verdict() {
      (($# >= 3)) || usage
      local charter=$1 seq=$2 verdict=$3
      shift 3
      local gaps=()
      while (($#)); do
        case $1 in
          --gap)
            [[ $# -ge 2 && -n $2 ]] || usage
            gaps+=("$2")
            shift 2
            ;;
          *) usage ;;
        esac
      done
      check_charter "$charter"
      require_run
      [[ $seq =~ ^[0-9]+$ ]] || die "'$seq' is not a handoff number" 2
      case $verdict in
        approve) ;;
        reject) ((''${#gaps[@]} > 0)) || die "a reject names at least one gap, with --gap" 3 ;;
        *) die "the verdict is approve or reject, not '$verdict'" 2 ;;
      esac

      local from
      from=$(notes "$charter" | awk -F '\t' -v s="$seq" '$1 + 0 == s + 0 { print $2 }' | tail -n 1)
      [[ -n $from ]] || die "there is no handoff note $seq for $charter" 3

      local path=handoffs/$charter/$seq-$from.verdict-$run.yaml
      VERDICT=$verdict RUN=$run AT=$(date -u +%Y-%m-%dT%H:%M:%SZ) GAPS=$(gap_list "''${gaps[@]}") \
        yq -n '.verdict = strenv(VERDICT)
          | .gaps = (strenv(GAPS) | from_json) | .gaps style=""
          | .to_run = strenv(RUN)
          | .decided_by = "owner"
          | .recorded_by = strenv(RUN)
          | .at = strenv(AT)' |
        "$ame_km" write "$path" --message "Record the verdict ($verdict) on $charter handoff $seq" || exit $?
      echo "$km/$path"
    }

    # The gaps as a JSON list of strings, whatever characters they hold.
    gap_list() {
      local out="[" sep="" g
      for g in "$@"; do
        out+="$sep$(G=$g yq -n -o json 'strenv(G)')"
        sep=","
      done
      echo "$out]"
    }

    # Prints the verdicts of one note as JSON lines: the file, the resume run in its name,
    # and its YAML as JSON, or null when it doesn't parse.
    verdicts_of() {
      local dir=$1 base=$2 v name resume data
      for v in "$dir/$base".verdict-*.yaml; do
        [[ -e $v ]] || continue
        name=$(basename "$v")
        resume=''${name#"$base".verdict-}
        resume=''${resume%.yaml}
        data=$(yq -o json -I 0 '.' "$v" 2> /dev/null) || data=null
        [[ -n $data ]] || data=null
        jq -nc --arg file "''${v#"$km"/}" --arg run "$resume" --argjson data "$data" '{file: $file, run: $run, data: $data}'
      done | jq -sc .
    }

    # The verdict log reads ~/km and writes nothing. Verdicts reach it only through
    # `ame-handoff verdict`, which writes through ame-km.
    cmd_log() {
      local only="" since="" format=text check=false
      while (($#)); do
        case $1 in
          --charter)
            [[ $# -ge 2 ]] || usage
            only=$2
            check_charter "$only"
            shift 2
            ;;
          --since)
            [[ $# -ge 2 && $2 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2} ]] || die "--since takes a date, such as 2026-12-01" 2
            since=$2
            shift 2
            ;;
          --json)
            format=json
            shift
            ;;
          --check)
            check=true
            shift
            ;;
          *) usage ;;
        esac
      done
      [[ -d $km ]] || die "there is no $km"

      local dir charter seq from f created reason name base
      gathered=$(mktemp)
      trap 'rm -f "$gathered"' EXIT
      for dir in "$km"/handoffs/*/; do
        [[ -d $dir ]] || continue
        dir=''${dir%/}
        charter=$(basename "$dir")
        [[ -z $only || $charter == "$only" ]] || continue
        while IFS=$'\t' read -r seq from f; do
          [[ -n $f ]] || continue
          # When the note was first committed, in UTC, so dates compare as text.
          created=$(TZ=UTC git -C "$km" log --diff-filter=A --date=iso-strict-local --format=%cd -1 -- "''${f#"$km"/}" 2> /dev/null || true)
          reason=$(yq --front-matter=extract '.reason // ""' "$f" 2> /dev/null || true)
          jq -nc --arg charter "$charter" --argjson seq "$((10#$seq))" --arg from "$from" \
            --arg reason "$reason" --arg created "$created" --argjson verdicts "$(verdicts_of "$dir" "$seq-$from")" \
            '{charter: $charter, seq: $seq, from_run: $from, reason: (if $reason == "" then null else $reason end),
              created: (if $created == "" then null else $created end), orphan: false, verdicts: $verdicts}'
        done < <(notes "$charter") >> "$gathered"
        # A verdict whose note is gone counts against the log.
        for f in "$dir"/*.verdict-*.yaml; do
          [[ -e $f ]] || continue
          name=$(basename "$f")
          base=''${name%%.verdict-*}
          [[ ! -e $dir/$base.md ]] || continue
          [[ $base =~ ^([0-9]+)-(.+)$ ]] || continue
          jq -nc --arg charter "$charter" --argjson seq "$((10#''${BASH_REMATCH[1]}))" --arg from "''${BASH_REMATCH[2]}" \
            --argjson verdicts "$(verdicts_of "$dir" "$base")" \
            '{charter: $charter, seq: $seq, from_run: $from, orphan: true, verdicts: $verdicts}'
        done | sort -u >> "$gathered"
      done

      local out
      out=$(jq -rs --arg format "$format" --arg since "$since" -f ${./verdict-log.jq} "$gathered")
      printf '%s\n' "$out"
      if $check; then
        local s
        s=$(jq -rs --arg format json --arg since "$since" -f ${./verdict-log.jq} "$gathered" | jq -s 'last.summary')
        if [[ $(jq '.missing + .invalid_verdicts + .orphan_verdicts' <<< "$s") != 0 ]]; then
          echo "ame-handoff: the log has handoffs without a verdict, or verdicts that aren't valid" >&2
          exit 1
        fi
      fi
    }

    cmd=''${1:-}
    (($# == 0)) || shift
    case $cmd in
      note) cmd_note "$@" ;;
      context) cmd_context "$@" ;;
      verdict) cmd_verdict "$@" ;;
      log) cmd_log "$@" ;;
      *) usage ;;
    esac
  '';
}
