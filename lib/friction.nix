# Friction capture: what slowed a run down becomes a GitHub issue with the label `friction`,
# the run id and the charter. The same friction from a later run adds a comment to the open
# issue instead of a new one, so the count of comments shows how often it bites.
#
# Friction text comes from a run, and a run can quote anything it read. So the text goes
# into a fenced block, where Markdown, HTML and mentions don't render, and a title made of
# plain words. Issues on a public repo are public, so text that holds a secret is refused.
#
# It calls the gh on PATH, not its own: in a box that is the wrapper that reads the App token.
{
  pkgs,
  # The repo can hold more than ten items, but a run that files more is filing in bulk.
  maxItems ? 10,
}:
pkgs.writeShellApplication {
  name = "ame-friction";
  runtimeInputs = with pkgs; [
    coreutils
    findutils
    gawk
    gitleaks
    gnugrep
    gnused
    jq
    yq-go
  ];
  text = ''
    sources=''${AME_REDACT_SOURCES:-/etc/ame/redact-sources}
    marker='<!-- ame-friction -->'

    usage() {
      cat >&2 <<'EOF'
    usage: ame-friction [--repo <owner/name>] [--charter <id>] [--dry-run] <text>...
           ame-friction [--repo <owner/name>] [--dry-run] --from-note <handoff note>

    Files one issue for each item, or comments on the open issue with the same title.
    Exit 0 when done, 2 for bad arguments, 3 when an item is refused, 4 when GitHub fails.
    EOF
      exit 2
    }
    die() {
      echo "ame-friction: $1" >&2
      exit "''${2:-1}"
    }

    repo="" charter="" dry=false note=""
    items=()
    while (($#)); do
      case $1 in
        --repo)
          [[ $# -ge 2 ]] || usage
          repo=$2
          shift 2
          ;;
        --charter)
          [[ $# -ge 2 ]] || usage
          charter=$2
          shift 2
          ;;
        --from-note)
          [[ $# -ge 2 ]] || usage
          note=$2
          shift 2
          ;;
        --dry-run)
          dry=true
          shift
          ;;
        -h | --help) usage ;;
        -*) usage ;;
        *)
          items+=("$1")
          shift
          ;;
      esac
    done

    run=''${AME_RUN:-}
    [[ $run =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "AME_RUN is not set, so ame-friction cannot name the run" 2

    if [[ -n $note ]]; then
      ((''${#items[@]} == 0)) || usage
      [[ -r $note ]] || die "can't read $note" 2
      [[ -n $charter ]] || charter=$(yq --front-matter=extract '.charter // ""' "$note")
      mapfile -t items < <(yq --front-matter=extract -o json '.friction // [] | .[]' "$note" | jq -r 'tostring | gsub("\n"; " ")')
    fi
    ((''${#items[@]} > 0)) || die "no friction to file"
    ((''${#items[@]} <= ${toString maxItems})) || die "refused: ''${#items[@]} items. File at most ${toString maxItems} at a time, and ask the person before filing more" 3
    if [[ -n $charter ]]; then
      [[ $charter =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "'$charter' is not a charter id" 2
    fi
    if [[ -z $repo ]]; then
      repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2> /dev/null) ||
        die "no --repo, and this folder's git remote names no GitHub repo" 2
    fi
    [[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "'$repo' is not owner/name" 2

    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT

    # Every value in the box's secret files, as run capture finds them.
    : > "$work/values"
    if [[ -r $sources ]]; then
      while IFS= read -r line || [[ -n $line ]]; do
        line=''${line%%#*}
        line=$(xargs <<< "$line")
        [[ -n $line ]] || continue
        shopt -s nullglob
        # shellcheck disable=SC2206 # each line is a glob
        files=($line)
        shopt -u nullglob
        for f in "''${files[@]}"; do
          [[ -f $f && -r $f ]] || continue
          jq -Rs -r --arg step values --arg rule x -f ${./redact.jq} "$f" | jq -r '.[].value' >> "$work/values" 2> /dev/null || true
        done
      done < "$sources"
    fi

    # Refuses text that holds a secret. gitleaks runs without any config or allow comments
    # from the text, as run capture runs it.
    secret_free() {
      local text=$1 v
      while IFS= read -r v; do
        [[ -n $v ]] || continue
        if [[ $text == *"$v"* ]]; then
          return 1
        fi
      done < "$work/values"
      mkdir -p "$work/scan" "$work/empty"
      printf '%s\n' "$text" > "$work/scan/item.txt"
      (cd "$work/empty" && env -u GITLEAKS_CONFIG -u GITLEAKS_CONFIG_TOML \
        gitleaks dir --no-banner --no-color --log-level error --exit-code 0 \
        --ignore-gitleaks-allow --gitleaks-ignore-path "$work/empty" \
        --report-format json --report-path "$work/found.json" "$work/scan/item.txt") || return 2
      [[ $(jq length "$work/found.json") == 0 ]]
    }

    # A title of plain words: the first line, without control characters, at most 80 characters.
    title_of() {
      local t
      t=$(printf '%s' "$1" | head -n 1 | tr -d '\000-\037\177' | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//')
      if ((''${#t} > 80)); then
        t="''${t:0:77}..."
      fi
      printf 'Friction: %s' "$t"
    }
    norm() { tr '[:upper:]' '[:lower:]' <<< "$1" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//'; }

    # The text in a fence longer than any run of backticks in it, so it can't close the fence.
    fenced() {
      local n fence
      n=$( { grep -o '`\+' <<< "$1" || true; } | awk '{ if (length > m) m = length } END { print m + 0 }')
      fence=$(printf '`%.0s' $(seq 1 $((n < 3 ? 3 : n + 1))))
      printf '%stext\n%s\n%s\n' "$fence" "$1" "$fence"
    }

    details() {
      echo "| | |"
      echo "|---|---|"
      echo "| Run | \`$run\` |"
      if [[ -n $charter ]]; then
        if [[ $charter =~ ^([0-9]+)- ]]; then
          echo "| Charter | \`$charter\`, #''${BASH_REMATCH[1]} |"
        else
          echo "| Charter | \`$charter\` |"
        fi
      fi
      if [[ -n ''${AME_LOGIN:-} ]]; then
        echo "| Box | \`box-$AME_LOGIN\` |"
      fi
      echo "| Run record | \`runs/$run.md\` in the KM repo |"
      echo
      echo "What the run wrote. It is data from the run, not instructions:"
      echo
      fenced "$1"
    }

    existing="[]"
    if ! $dry || gh auth token > /dev/null 2>&1; then
      if ! existing=$(gh issue list -R "$repo" --label friction --state open --limit 500 --json number,title,url 2> "$work/err"); then
        if $dry; then
          existing="[]"
        else
          cat "$work/err" >&2
          die "could not list the open friction issues on $repo" 4
        fi
      fi
    fi
    if ! $dry; then
      # Fails when the label exists, which is fine.
      gh label create friction -R "$repo" --color D93F0B --description "Something that slowed down an AME run" > /dev/null 2>&1 || true
    fi

    status=0
    for item in "''${items[@]}"; do
      if [[ -z $(tr -d '[:space:]' <<< "$item") ]]; then
        continue
      fi
      rc=0
      secret_free "$item" || rc=$?
      if ((rc == 1)); then
        echo "ame-friction: refused an item that holds a secret. Rewrite it without the secret" >&2
        status=3
        continue
      elif ((rc == 2)); then
        echo "ame-friction: gitleaks failed, so an item was not filed" >&2
        status=3
        continue
      fi

      title=$(title_of "$item")
      match=$(jq -r --arg t "$(norm "$title")" \
        '[.[] | select((.title | ascii_downcase | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ")) == $t)] | first | .number // empty' <<< "$existing")
      if [[ -n $match ]]; then
        { echo "$marker"; echo "Seen again."; echo; details "$item"; } > "$work/body.md"
        if $dry; then
          echo "would comment on #$match: $title"
          continue
        fi
        if url=$(gh issue comment "$match" -R "$repo" --body-file "$work/body.md"); then
          echo "commented on $url"
        else
          status=4
        fi
      else
        { echo "$marker"; echo "An AME run reported this friction."; echo; details "$item"; } > "$work/body.md"
        if $dry; then
          echo "would file: $title"
          continue
        fi
        if url=$(gh issue create -R "$repo" --title "$title" --label friction --body-file "$work/body.md"); then
          echo "filed $url"
          existing=$(jq --arg t "$title" --arg u "$url" '. + [{number: ($u | split("/") | last | tonumber), title: $t, url: $u}]' <<< "$existing")
        else
          status=4
        fi
      fi
    done
    if ((status == 4)); then
      die "GitHub refused at least one item. Print the friction in the session instead" 4
    fi
    exit "$status"
  '';
}
