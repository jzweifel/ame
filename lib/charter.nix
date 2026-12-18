# The charter generator. `ame-charter new --issue <n>` drafts charters/<n>-<slug>.md from the
# KM template and the GitHub issue, and commits it through ame-km as a draft.
#
# Only the owner sets a charter's goal and constraints. The generator fills them from flags
# or from the issue's "## Goal" and "## Constraints" sections, and anyone can open an issue
# on a public repo, so they are only a proposal: the charter stays `draft` until the owner
# confirms them and approves it.
#
# It calls the gh on PATH, not its own: in a box that is the wrapper that reads the App token.
{
  pkgs,
  # The KM tools from ./km.nix.
  km,
}:
let
  inherit (pkgs) lib;
in
pkgs.writeShellApplication {
  name = "ame-charter";
  runtimeInputs = with pkgs; [
    coreutils
    gawk
    gnugrep
    gnused
    jq
    yq-go
  ];
  text = ''
    template=${km.template}/templates/charter.md
    ame_km=${lib.getExe km.ameKm}
    begin='<!-- ame-charter -->'
    end='<!-- /ame-charter -->'

    usage() {
      cat >&2 <<'EOF'
    usage: ame-charter new --issue <n> [--repo <owner/name>] [--slug <slug>] [--goal <text>]
                           [--constraint <text>]... [--phase <phase>] [--dry-run]

    Drafts charters/<n>-<slug>.md with status draft and commits it through ame-km. With KM
    off, it adds the draft to the end of the issue body instead. --dry-run prints the draft.
    Exit 0 when done, 2 for bad arguments, 3 when refused, 4 when GitHub or the push fails.
    EOF
      exit 2
    }
    die() {
      echo "ame-charter: $1" >&2
      exit "''${2:-1}"
    }

    [[ ''${1:-} == new ]] || usage
    shift
    issue="" repo="" slug="" goal="" phase=design dry=false
    constraints=()
    while (($#)); do
      case $1 in
        --issue | --repo | --slug | --goal | --constraint | --phase)
          [[ $# -ge 2 ]] || usage
          case $1 in
            --issue) issue=$2 ;;
            --repo) repo=$2 ;;
            --slug) slug=$2 ;;
            --goal) goal=$2 ;;
            --constraint) constraints+=("$2") ;;
            --phase) phase=$2 ;;
          esac
          shift 2
          ;;
        --dry-run)
          dry=true
          shift
          ;;
        *) usage ;;
      esac
    done
    [[ $issue =~ ^[0-9]+$ ]] || die "--issue takes an issue number" 2
    [[ $phase =~ ^[a-z]+$ ]] || die "--phase takes a word, such as design, build or verify" 2
    run=''${AME_RUN:-}
    [[ $run =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "AME_RUN is not set, so ame-charter cannot name the run" 2
    if [[ -z $repo ]]; then
      repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner 2> /dev/null) ||
        die "no --repo, and this folder's git remote names no GitHub repo" 2
    fi
    [[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "'$repo' is not owner/name" 2

    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    gh issue view "$issue" -R "$repo" --json number,title,body,author,state > "$work/issue.json" ||
      die "could not read issue $issue on $repo" 4

    if [[ -z $slug ]]; then
      # The title in lower case, without a trailing "(...)", cut at a word to 40 characters.
      slug=$(jq -r '.title | sub("\\s*\\([^)]*\\)\\s*$"; "") | ascii_downcase | gsub("[^a-z0-9]+"; "-") | ltrimstr("-") | rtrimstr("-")' "$work/issue.json")
      if ((''${#slug} > 40)); then
        slug=''${slug:0:40}
        slug=''${slug%-*}
      fi
    fi
    id=$issue-$slug
    [[ $id =~ ^[0-9]+-[a-z0-9][a-z0-9-]*$ ]] || die "'$id' is not a charter id. Pass --slug" 2

    # A section of the issue body: the lines after "## <name>" up to the next heading.
    section() {
      jq -r '.body // ""' "$work/issue.json" | tr -d '\r' |
        awk -v name="$1" '/^##+ / { on = (tolower($0) ~ "^##+ " name "$") ; next } on'
    }
    if [[ -z $goal ]]; then
      goal=$(section goal | awk 'NF' | tr '\n' ' ' | sed 's/ *$//')
    fi
    if ((''${#constraints[@]} == 0)); then
      mapfile -t constraints < <(section constraints | sed -n 's/^[[:space:]]*[-*][[:space:]]\{1,\}//p')
    fi

    printf '%s\n' "''${constraints[@]}" | jq -R . | jq -s 'map(select(length > 0))' > "$work/constraints.json"
    jq -r '.author.login // ""' "$work/issue.json" > "$work/author"
    ID=$id ISSUE="$repo#$issue" GOAL=$goal PHASE=$phase \
      yq --front-matter=process \
        '.id = strenv(ID) | .issue = strenv(ISSUE) | .goal = strenv(GOAL)
         | .constraints = load("'"$work/constraints.json"'") | .constraints style="" | .phase = strenv(PHASE) | .status = "draft"' \
        "$template" > "$work/charter.md"
    {
      echo
      echo "Drafted by run $run from $repo#$issue, opened by $(< "$work/author")."
      echo "The goal and constraints are a proposal from the issue. The owner confirms or edits them, then sets status: approved."
    } >> "$work/charter.md"

    if $dry; then
      cat "$work/charter.md"
      exit 0
    fi

    if [[ ''${AME_KM_MODE:-} != off ]]; then
      rc=0
      "$ame_km" charter-new "$id" < "$work/charter.md" || rc=$?
      case $rc in
        0) echo "drafted ''${AME_KM_DIR:-$HOME/km}/charters/$id.md" ;;
        4) die "drafted charters/$id.md, but could not push it. The next ame-km sync retries" 4 ;;
        *) exit "$rc" ;;
      esac
      exit 0
    fi

    # KM off: the draft goes at the end of the issue body, between markers. The owner's
    # text above it stays as it is, and a second draft is refused.
    jq -r '.body // ""' "$work/issue.json" > "$work/body.md"
    if grep -qF "$begin" "$work/body.md"; then
      die "refused: issue $issue already holds a charter draft" 3
    fi
    {
      echo
      echo "$begin"
      echo "## Charter (draft)"
      echo
      echo '```yaml'
      yq --front-matter=extract '.' "$work/charter.md" | sed '/^---$/d'
      echo '```'
      echo
      tail -n 2 "$work/charter.md"
      echo "$end"
    } >> "$work/body.md"
    gh issue edit "$issue" -R "$repo" --body-file "$work/body.md" > /dev/null ||
      die "could not add the draft to issue $issue" 4
    echo "drafted the charter in https://github.com/$repo/issues/$issue"
  '';
}
