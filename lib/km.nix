# KM: the knowledge repo at ~/km. Every write goes through `ame-km`, which locks the repo,
# commits only a path that the calling run owns, then rebases and pushes.
# `km-init` seeds a new KM repo from the template in km/template.
# rev names the ame commit that the template comes from, so a KM repo records its origin.
# The box image holds no commit, so that a new commit that leaves the template alone doesn't
# change the image. In a box, the deploy passes the commit as AME_REV. Without either, the
# template's store path names it.
{
  pkgs,
  rev ? null,
}:
let
  inherit (pkgs) lib;
  template = ../km/template;
  origin = if rev != null then rev else "\${AME_REV:-${baseNameOf "${template}"}}";

  # The layout version that this ame-km reads and writes. A template change that moves or
  # renames a field bumps it, and ame-km then refuses repos with a newer one.
  format = 1;

  kmInit = pkgs.writeShellApplication {
    name = "km-init";
    runtimeInputs = with pkgs; [
      coreutils
      git
      yq-go
    ];
    text = ''
      usage() {
        echo "usage: km-init <dir> [--remote <url>]" >&2
        exit 2
      }
      die() {
        echo "km-init: $1" >&2
        exit 1
      }

      dir=""
      remote=""
      while (($#)); do
        case $1 in
          --remote)
            [[ $# -ge 2 ]] || usage
            remote=$2
            shift 2
            ;;
          -h | --help) usage ;;
          -*) usage ;;
          *)
            [[ -z $dir ]] || usage
            dir=$1
            shift
            ;;
        esac
      done
      [[ -n $dir ]] || usage

      # The directory is empty, or holds only a clone of an empty repo, such as a fresh
      # checkout of the KM repo on GitHub.
      existing_git=false
      if [[ -e $dir ]]; then
        [[ -d $dir ]] || die "$dir is not a directory"
        others=$(find "$dir" -mindepth 1 -maxdepth 1 ! -name .git | head -n 1)
        [[ -z $others ]] || die "$dir is not empty"
        if [[ -e $dir/.git ]]; then
          if git -C "$dir" rev-parse -q --verify HEAD > /dev/null; then
            die "$dir is a git repo that already has commits"
          fi
          existing_git=true
        fi
      fi

      mkdir -p "$dir"
      cp -r --no-preserve=mode ${template}/. "$dir/"

      if $existing_git; then
        # An empty repo can name another default branch, such as master. KM always uses main.
        git -C "$dir" symbolic-ref HEAD refs/heads/main
        if [[ -n $remote ]]; then
          if current=$(git -C "$dir" remote get-url origin 2> /dev/null); then
            [[ $current == "$remote" ]] || die "$dir already has the remote $current, not $remote"
          else
            git -C "$dir" remote add origin "$remote"
          fi
        elif git -C "$dir" remote get-url origin > /dev/null 2>&1; then
          remote=$(git -C "$dir" remote get-url origin)
        fi
      else
        git -C "$dir" init -q -b main
        if [[ -n $remote ]]; then
          git -C "$dir" remote add origin "$remote"
        fi
      fi

      mode=local
      if [[ -n $remote ]]; then
        mode=git
        git -C "$dir" config branch.main.remote origin
        git -C "$dir" config branch.main.merge refs/heads/main
      fi
      MODE=$mode AT=$(date -u +%Y-%m-%dT%H:%M:%SZ) REV="${origin}" \
        yq -i '.mode = strenv(MODE) | .created = {"at": strenv(AT), "ame": strenv(REV)}' "$dir/.ame-km.yaml"

      git -C "$dir" add -- .
      git -C "$dir" commit -q -m "Seed KM from the ame template"
      echo "km-init: made $dir in $mode mode, on branch main"
      if [[ $mode == git ]]; then
        echo "km-init: push the first commit with: git -C $dir push -u origin main"
      fi
    '';
  };

  ameKm = pkgs.writeShellApplication {
    name = "ame-km";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      git
      util-linux
      yq-go
    ];
    text = ''
      km=''${AME_KM_DIR:-''${HOME:?}/km}
      known_format=${toString format}
      lock_wait=''${AME_KM_LOCK_WAIT:-120}
      retry_delay=''${AME_KM_RETRY_DELAY:-2}

      usage() {
        cat >&2 <<'EOF'
      usage: ame-km write <path> [--message <m>]   content on stdin
             ame-km charter-new <id>              a draft charter on stdin
             ame-km charter-append <id> decisions|open_questions <text>
             ame-km sync
             ame-km adopt [<url>]
             ame-km status
      EOF
        exit 2
      }
      die() {
        echo "ame-km: $1" >&2
        exit "''${2:-1}"
      }

      # The identity's mode comes from the box. With KM off, ame-km writes nothing, even
      # when an old ~/km is still on the volume.
      if [[ ''${AME_KM_MODE:-} == off ]]; then
        die "KM is off" 5
      fi

      g() { git -C "$km" "$@"; }
      gitdir=""

      # Prints the first thing that stops ame-km from using the repo, or nothing.
      problem() {
        if [[ ! -d $km ]]; then
          echo "there is no $km"
          return
        fi
        local top
        if ! top=$(g rev-parse --show-toplevel 2> /dev/null) || [[ $top != "$(cd "$km" && pwd -P)" ]]; then
          echo "$km is not a git repo"
          return
        fi
        gitdir=$(g rev-parse --absolute-git-dir)
        if [[ ! -f $km/.ame-km.yaml ]]; then
          echo "$km has no .ame-km.yaml, so it is not a KM repo"
          return
        fi
        local f m
        f=$(yq '.format // ""' "$km/.ame-km.yaml")
        if [[ ! $f =~ ^[0-9]+$ ]]; then
          echo "$km/.ame-km.yaml has no valid format"
          return
        fi
        if ((f > known_format)); then
          echo "$km uses format $f, which is newer than this ame-km knows ($known_format)"
          return
        fi
        m=$(yq '.mode // ""' "$km/.ame-km.yaml")
        if [[ $m != git && $m != local ]]; then
          echo "$km/.ame-km.yaml has mode '$m', not git or local"
          return
        fi
        if [[ -d $gitdir/rebase-merge || -d $gitdir/rebase-apply ]]; then
          echo "$km is in the middle of a rebase"
          return
        fi
        if [[ -n $(g status --porcelain) ]]; then
          echo "$km has changes nobody committed"
          return
        fi
      }
      require_repo() {
        local p
        p=$(problem)
        [[ -z $p ]] || die "$p. A person fixes it, and ame-km writes nothing until then"
        gitdir=$(g rev-parse --absolute-git-dir)
      }
      repo_mode() { yq '.mode' "$km/.ame-km.yaml"; }
      branch() { g symbolic-ref --short HEAD; }

      # Check the repo only after this, under the lock: another writer's file sits uncommitted
      # in the tree for a moment, and a check before the lock would call the tree dirty.
      lock() {
        local wait=''${1:-$lock_wait}
        if [[ ! -d $km ]] || ! gitdir=$(g rev-parse --absolute-git-dir 2> /dev/null); then
          require_repo
        fi
        exec 9>> "$gitdir/ame-km.lock"
        flock -w "$wait" 9 || die "another ame-km held the lock for $wait seconds"
      }

      require_run() {
        run=''${AME_RUN:-}
        [[ -n $run ]] || die "AME_RUN is not set, so ame-km cannot tell which run is writing" 3
        [[ $run =~ ^[A-Za-z0-9][A-Za-z0-9-]*$ ]] || die "the run id '$run' is not valid" 3
      }

      # A run may write only files whose names hold its own run id.
      owned() {
        local p=$1 r=$2 seg='[A-Za-z0-9][A-Za-z0-9._-]*'
        [[ $p != *..* ]] || return 1
        local runs="^runs/$r\.md$"
        local handoffs="^handoffs/$seg/[0-9]+-$r\.md$"
        # A verdict names the handoff's run, then the run that records the verdict.
        local verdicts="^handoffs/$seg/[0-9]+-[A-Za-z0-9][A-Za-z0-9-]*\.verdict-$r\.yaml$"
        local reports="^reports/$seg/[0-9]{4}-[0-9]{2}-[0-9]{2}-$r\.md$"
        [[ $p =~ $runs || $p =~ $handoffs || $p =~ $verdicts || $p =~ $reports ]]
      }

      commit_path() {
        local path=$1 message=$2
        local args=(-q --only -m "$message" --trailer "AME-Run: $run")
        if [[ -n ''${AME_STACK_HASH:-} ]]; then
          args+=(--trailer "AME-Stack: $AME_STACK_HASH")
        fi
        g add -- "$path"
        if g diff --cached --quiet -- "$path"; then
          echo "ame-km: $path is unchanged"
          return 0
        fi
        if ! g commit "''${args[@]}" -- "$path"; then
          # Leave the tree as it was, so the next write isn't refused for a dirty tree.
          g reset -q -- "$path"
          if g cat-file -e "HEAD:$path" 2> /dev/null; then
            g checkout -q HEAD -- "$path"
          else
            rm -f "$km/$path"
          fi
          die "could not commit $path"
        fi
      }

      note_unpushed() {
        local b
        b=$(branch)
        if g rev-parse -q --verify "refs/remotes/origin/$b" > /dev/null; then
          g rev-list "origin/$b..HEAD"
        else
          g rev-list HEAD
        fi > "$gitdir/ame-km-unpushed"
      }

      # A rejected push is normal when another box pushed first, so git's output goes to a
      # log, and only the last failed try's log reaches stderr.
      sync_once() {
        local b=$1
        {
          GIT_TERMINAL_PROMPT=0 g fetch -q origin || return 1
          if g rev-parse -q --verify "refs/remotes/origin/$b" > /dev/null; then
            if ! g rebase -q "origin/$b"; then
              g rebase --abort || true
              return 1
            fi
          fi
          GIT_TERMINAL_PROMPT=0 g push -q origin "HEAD:refs/heads/$b"
        } > "$gitdir/ame-km-sync.log" 2>&1
      }

      # Call with the lock held. Returns 1 when commits stay local.
      sync_locked() {
        [[ $(repo_mode) == git ]] || return 0
        if ! g remote get-url origin > /dev/null 2>&1; then
          note_unpushed
          echo "ame-km: $km has no origin remote" >&2
          return 1
        fi
        local b try delay=$retry_delay
        b=$(branch)
        for try in 1 2 3; do
          if sync_once "$b"; then
            rm -f "$gitdir/ame-km-unpushed"
            date -u +%Y-%m-%dT%H:%M:%SZ > "$gitdir/ame-km-last-sync"
            return 0
          fi
          if ((try < 3)); then
            sleep "$delay"
            delay=$((delay * 2))
          fi
        done
        cat "$gitdir/ame-km-sync.log" >&2
        note_unpushed
        return 1
      }

      cmd_write() {
        local path="" message=""
        while (($#)); do
          case $1 in
            --message)
              [[ $# -ge 2 ]] || usage
              message=$2
              shift 2
              ;;
            -*) usage ;;
            *)
              [[ -z $path ]] || usage
              path=$1
              shift
              ;;
          esac
        done
        [[ -n $path ]] || usage
        require_run
        owned "$path" "$run" || die "refused: run $run does not own $path" 3
        [[ -n $message ]] || message="Write $path"

        tmp=$(mktemp)
        trap 'rm -f "$tmp"' EXIT
        cat > "$tmp"

        lock
        require_repo
        mkdir -p "$km/$(dirname "$path")"
        cp "$tmp" "$km/$path"
        commit_path "$path" "$message"
        sync_locked || die "committed $path, but could not push it. The next ame-km sync retries" 4
      }

      cmd_charter_append() {
        [[ $# -ge 3 ]] || usage
        local id=$1 field=$2
        shift 2
        local text="$*"
        [[ $id =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && $id != *..* ]] || die "refused: '$id' is not a charter id" 3
        case $field in
          decisions | open_questions) ;;
          *) die "refused: runs may only append to decisions and open_questions" 3 ;;
        esac
        require_run
        local path=charters/$id.md

        lock
        require_repo
        [[ -f $km/$path ]] || die "there is no charter $id"
        local owner_fields='[.goal, .constraints, .id, .status]'
        local before after
        before=$(yq --front-matter=extract -o=json "$owner_fields" "$km/$path")
        AT=$(date -u +%Y-%m-%dT%H:%M:%SZ) BY="run $run" TEXT=$text \
          yq --front-matter=process -i ".$field = ((.$field // []) + [{\"at\": strenv(AT), \"by\": strenv(BY), \"text\": strenv(TEXT)}])" "$km/$path"
        after=$(yq --front-matter=extract -o=json "$owner_fields" "$km/$path")
        if [[ $before != "$after" ]]; then
          g checkout -q HEAD -- "$path"
          die "appending changed a field the owner owns, so nothing was written"
        fi
        commit_path "$path" "Append to $field in charter $id"
        sync_locked || die "committed $path, but could not push it. The next ame-km sync retries" 4
      }

      # The only way a run creates a charter: once, as a draft. Only the owner approves one,
      # so a run can never write a charter that directs other runs.
      cmd_charter_new() {
        (($# == 1)) || usage
        local id=$1
        [[ $id =~ ^[0-9]+-[a-z0-9][a-z0-9-]*$ ]] || die "refused: '$id' is not a charter id, <issue>-<slug>" 3
        require_run
        local path=charters/$id.md

        tmp=$(mktemp)
        trap 'rm -f "$tmp"' EXIT
        cat > "$tmp"
        local fid fstatus
        fid=$(yq --front-matter=extract '.id // ""' "$tmp" 2> /dev/null) || die "refused: the charter has no valid frontmatter" 3
        fstatus=$(yq --front-matter=extract '.status // ""' "$tmp")
        [[ $fid == "$id" ]] || die "refused: the charter's id is '$fid', not $id" 3
        [[ $fstatus == draft ]] || die "refused: a new charter is a draft. Only the owner approves one" 3

        lock
        require_repo
        # Another box may have drafted it already.
        if [[ $(repo_mode) == git ]]; then
          GIT_TERMINAL_PROMPT=0 g fetch -q origin 2> /dev/null || true
          if g cat-file -e "origin/$(branch):$path" 2> /dev/null; then
            die "refused: charter $id already exists in the KM repo" 3
          fi
        fi
        [[ ! -e $km/$path ]] || die "refused: charter $id already exists" 3
        mkdir -p "$km/charters"
        cp "$tmp" "$km/$path"
        commit_path "$path" "Draft charter $id"
        sync_locked || die "committed $path, but could not push it. The next ame-km sync retries" 4
      }

      cmd_sync() {
        (($# == 0)) || usage
        lock
        require_repo
        [[ $(repo_mode) == git ]] || exit 0
        sync_locked || die "could not sync $km. Its commits stay local until the next sync" 4
      }

      cmd_adopt() {
        (($# <= 1)) || usage
        local url=''${1:-''${AME_KM_REPO:-}}
        [[ -n $url ]] || die "no KM repo to adopt into. Set km.repo, or pass a URL" 2
        lock
        require_repo
        [[ $(repo_mode) == local ]] || die "$km is already in git mode"
        if current=$(g remote get-url origin 2> /dev/null); then
          [[ $current == "$url" ]] || die "$km already has the remote $current, not $url"
        else
          g remote add origin "$url"
        fi
        local heads
        if ! heads=$(GIT_TERMINAL_PROMPT=0 g ls-remote --heads origin); then
          g remote remove origin
          die "could not reach $url"
        fi
        if [[ -n $heads ]]; then
          g remote remove origin
          die "refused: $url already has commits. adopt only moves a local KM into an empty repo" 3
        fi
        local b
        b=$(branch)
        g config "branch.$b.remote" origin
        g config "branch.$b.merge" "refs/heads/$b"
        yq -i '.mode = "git"' "$km/.ame-km.yaml"
        g commit -q --only -m "Adopt $url as the KM repo" -- .ame-km.yaml
        sync_locked || die "adopted $url, but could not push. The next ame-km sync retries" 4
        echo "ame-km: $km now syncs with $url"
      }

      cmd_status() {
        (($# == 0)) || usage
        local p wrong=false
        # Wait out a write in progress, so its uncommitted file doesn't read as a problem.
        if [[ -d $km ]] && gitdir=$(g rev-parse --absolute-git-dir 2> /dev/null); then
          lock 10
        fi
        p=$(problem)
        echo "dir: $km"
        if [[ -n $p && ! -f $km/.ame-km.yaml ]]; then
          echo "mode: unknown"
          echo "problem: $p"
          exit 1
        fi
        local m
        m=$(repo_mode)
        echo "mode: $m"
        gitdir=$(g rev-parse --absolute-git-dir 2> /dev/null || true)
        if [[ -n $gitdir && -s $gitdir/ame-km-last-sync ]]; then
          echo "last sync: $(cat "$gitdir/ame-km-last-sync")"
        elif [[ $m == git ]]; then
          echo "last sync: never"
        fi
        if [[ -n $gitdir && -s $gitdir/ame-km-unpushed ]]; then
          echo "unpushed: $(wc -l < "$gitdir/ame-km-unpushed") commits"
          wrong=true
        fi
        if [[ $m == local ]]; then
          if [[ -n ''${AME_KM_REPO:-} ]]; then
            echo "problem: local KM, but a KM repo is set. Run ame-km adopt to move it there"
            wrong=true
          else
            echo "note: local, not backed up"
          fi
        fi
        if [[ -n $p ]]; then
          echo "problem: $p"
          wrong=true
        fi
        if $wrong; then
          exit 1
        fi
      }

      cmd=''${1:-}
      (($# == 0)) || shift
      case $cmd in
        write) cmd_write "$@" ;;
        charter-new) cmd_charter_new "$@" ;;
        charter-append) cmd_charter_append "$@" ;;
        sync) cmd_sync "$@" ;;
        adopt) cmd_adopt "$@" ;;
        status) cmd_status "$@" ;;
        *) usage ;;
      esac
    '';
  };
  # The Claude Code SessionStart hook. It prints `ame-km status` into the session only when
  # something is wrong, then syncs in the background so the session never waits on the network.
  sessionStart = pkgs.writeShellApplication {
    name = "ame-km-session-start";
    runtimeInputs = with pkgs; [
      coreutils
      util-linux
    ];
    text = ''
      if [[ ''${AME_KM_MODE:-} == off ]]; then
        exit 0
      fi
      # Status first: a sync in progress holds the lock that status waits for.
      if ! out=$(${lib.getExe ameKm} status 2>&1); then
        printf 'ame-km reports a problem with ~/km:\n%s\n' "$out"
      fi
      setsid timeout 20 ${lib.getExe ameKm} sync < /dev/null > /dev/null 2>&1 &
      exit 0
    '';
  };
in
{
  inherit
    template
    kmInit
    ameKm
    sessionStart
    ;
}
