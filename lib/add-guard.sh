# Refuses bulk staging: `git add -A`, `--all`, `.`, `:/` and the like. Claude Code runs it before each Bash command.
# Bulk adds pick up stray files, such as the `result` link that `nix build` leaves, so an agent stages files by name.
# It splits the command into simple commands, so it also sees `git -C dir add -A` after `&&`, `;` or `|`.
# shortcut: it matches command text, so a script the agent writes can still get past it.
# Splits $1 into simple commands. Prints each word followed by a NUL, and an empty word after each command.
# It honours quotes and backslashes, treats ; & | ( ) newline and backtick as command breaks, and skips heredoc bodies.
split_commands() {
  local s=$1 word="" quote="" c rest line delim="" pending=""
  local -i i have=0 want_delim=0 len=${#s}
  emit() {
    if ((have)); then
      printf '%s\0' "$word"
      if ((want_delim)); then
        pending=$word
        want_delim=0
      fi
    fi
    word=""
    have=0
  }
  for ((i = 0; i < len; i++)); do
    c=${s:i:1}
    if [[ -n $quote ]]; then
      if [[ $c == "$quote" ]]; then
        quote=""
      elif [[ $c == "\\" && $quote == '"' ]] && ((i + 1 < len)); then
        i+=1
        word+=${s:i:1}
      else
        word+=$c
      fi
      continue
    fi
    case $c in
      "'" | '"')
        quote=$c
        have=1
        ;;
      "\\")
        i+=1
        word+=${s:i:1}
        have=1
        ;;
      " " | $'\t')
        emit
        ;;
      "<")
        emit
        # A heredoc: the next word is its delimiter, and its body starts at the next newline.
        if [[ ${s:i:2} == "<<" && ${s:i:3} != "<<<" ]]; then
          i+=1
          [[ ${s:i+1:1} == - ]] && i+=1
          want_delim=1
        fi
        ;;
      ";" | "&" | "|" | "(" | ")" | $'\n' | '`')
        emit
        printf '\0'
        if [[ $c == $'\n' && -n $pending ]]; then
          delim=$pending
          pending=""
          # Skip the body up to the line that holds only the delimiter.
          rest=${s:i+1}
          while [[ -n $rest ]]; do
            line=${rest%%$'\n'*}
            if [[ $line == "$rest" ]]; then rest=""; else rest=${rest#*$'\n'}; fi
            i+=$((${#line} + 1))
            line=${line#"${line%%[!$'\t']*}"}
            [[ $line == "$delim" ]] && break
          done
        fi
        ;;
      *)
        word+=$c
        have=1
        ;;
    esac
  done
  emit
  printf '\0'
}

# True when a pathspec names the whole tree or a whole directory rather than files.
bulk_pathspec() {
  local p=$1
  # `:/` and `:(top)` make the rest relative to the top of the repo.
  case $p in
    :/*) p=${p#:/} ;;
    ":(top)"*) p=${p#":(top)"} ;;
    :) return 0 ;;
  esac
  # Strip ./ and ../ steps and trailing slashes. Nothing is left of `.`, `./`, `../..` or `:/`.
  while [[ $p == ./* || $p == ../* ]]; do p=${p#*/}; done
  while [[ $p == */ ]]; do p=${p%/}; done
  [[ -z $p || $p == . || $p == .. || $p == "*" ]]
}

# True when the words of one simple command stage files in bulk.
bulk_add() {
  local -a w=("$@")
  local -i i j n=${#w[@]} opts=1
  # Skip variable assignments and wrappers such as env or sudo, with their options, to reach the command name.
  # Only git in that place counts, so `echo git add .` passes.
  for ((i = 0; i < n; i++)); do
    case ${w[i]} in
      *=* | -* | env | sudo | command | exec | time | nice | nohup | xargs | builtin) ;;
      *) break ;;
    esac
  done
  [[ $i -lt $n && ${w[i]##*/} == git ]] || return 1
  # Skip git's global options. These take their value as the next word.
  for ((j = i + 1; j < n; j++)); do
    case ${w[j]} in
      -C | -c | --git-dir | --work-tree | --namespace | --config-env | --super-prefix) j+=1 ;;
      -*) ;;
      *) break ;;
    esac
  done
  [[ $j -lt $n && (${w[j]} == add || ${w[j]} == stage) ]] || return 1
  for ((j = j + 1; j < n; j++)); do
    if ((opts)); then
      case ${w[j]} in
        --)
          opts=0
          continue
          ;;
        --all | --no-ignore-removal) return 0 ;;
        --*) continue ;;
        # git add's short options take no values, so -A can hide in a cluster such as -Av.
        -*A*) return 0 ;;
        -*) continue ;;
      esac
    fi
    if bulk_pathspec "${w[j]}"; then return 0; fi
  done
  return 1
}

# Checks each simple command. It also checks the script that `bash -c` or `eval` runs,
# but not other quoted words, so a commit message that mentions `git add .` passes.
check() {
  local depth=$1 word prev=""
  local -a words=()
  while IFS= read -r -d "" word; do
    if [[ -n $word ]]; then
      if ((depth < 3)) && [[ $prev == -*c || $prev == eval ]] && check $((depth + 1)) "$word"; then
        return 0
      fi
      words+=("$word")
      prev=$word
      continue
    fi
    if ((${#words[@]})) && bulk_add "${words[@]}"; then return 0; fi
    words=()
    prev=""
  done < <(split_commands "$2")
  return 1
}

command=$(jq -r '.tool_input.command // empty')
if check 0 "$command"; then
  echo "AME blocks bulk staging (git add -A, --all, . or :/). It picks up stray files, such as the result link that nix build leaves. Stage files by name, for example: git add lib/foo.nix docs/bar.md. Check git status first." >&2
  exit 2
fi
