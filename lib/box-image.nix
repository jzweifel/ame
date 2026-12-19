# The box image: one image per deployment that carries every identity's stack.
# The StatefulSet picks the stack with AME_STACK, so all boxes share the image.
# pkgs must allow the unfree claude-code package.
{
  pkgs,
  stacks,
  # The KM tools from ./km.nix.
  km,
  # ame-handoff from ./handoff.nix, which the handoff and resume skills call.
  handoff,
  # ame-friction from ./friction.nix, which files friction as GitHub issues.
  friction,
  # ame-charter from ./charter.nix, which drafts charters.
  charter,
}:
let
  inherit (pkgs) lib;
  github = import ./github-app.nix { inherit pkgs; };

  # Keeps Remote Control running. It exits when the network drops for long
  # or before the user signs in, so retry until the pod stops.
  remoteControl = pkgs.writeShellApplication {
    name = "ame-remote-control";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      while true; do
        claude remote-control --spawn worktree --name "box-$AME_LOGIN" || true
        echo "ame: remote-control exited, restarting in 10 seconds"
        sleep 10
      done
    '';
  };

  # The pod's Tailscale sidecar. In userspace mode tailscaled hands inbound tailnet
  # connections to the pod's loopback, so the box's sshd answers on the tailnet name.
  # It runs in its own container, so the box never sees the auth key or the node key.
  tailscaleSidecar = pkgs.writeShellApplication {
    name = "ame-tailscale";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.tailscale
    ];
    text = ''
      login=''${AME_LOGIN:?}
      key=''${AME_TAILSCALE_AUTH_KEY_FILE:?}
      state=''${AME_TAILSCALE_STATE_DIR:?}
      socket=/run/tailscale/tailscaled.sock
      mkdir -p /run/tailscale

      # The key is only needed for the first login. Later starts log in with the node key in $state.
      if [[ ! -s $state/tailscaled.state ]]; then
        until [[ -s $key ]]; do
          echo "ame: waiting for a Tailscale auth key in $key"
          sleep 30
        done
      fi

      tailscaled --tun=userspace-networking --statedir="$state" --socket="$socket" &
      until [[ -S $socket ]]; do sleep 1; done

      up=(--hostname="box-$login" --accept-dns=false)
      if [[ -n ''${AME_TAILSCALE_LOGIN_SERVER:-} ]]; then
        up+=(--login-server="$AME_TAILSCALE_LOGIN_SERVER")
      fi
      # Ignored when the node is already logged in.
      if [[ -s $key ]]; then
        up+=(--auth-key="file:$key")
      fi
      tailscale --socket="$socket" up "''${up[@]}"
      # The pod restarts the container when tailscaled exits.
      wait
    '';
  };

  entrypoint = pkgs.writeShellApplication {
    name = "ame-entrypoint";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      jq
      openssh
      tmux
      util-linux
    ];
    text = ''
      login=''${AME_LOGIN:?}
      stack=''${AME_STACK:?}
      home=''${HOME:?}
      if [[ ! -d $stack ]]; then
        echo "ame: stack $stack is not in this image. Rebuild the image and the bundle together." >&2
        exit 1
      fi

      # Each pod holds one identity, so a fixed uid is enough. The root file system is writable.
      # The shadow entry is "*", not "!": sshd without PAM refuses accounts that start with "!".
      cat > /etc/passwd <<EOF
      root:x:0:0:root:/root:/bin/bash
      sshd:x:74:74:sshd privilege separation:/var/empty:/bin/false
      $login:x:1000:1000::$home:/bin/bash
      EOF
      printf 'root:x:0:\nsshd:x:74:\n%s:x:1000:\n' "$login" > /etc/group
      printf 'root:!:1::::::\nsshd:!:1::::::\n%s:*:1::::::\n' "$login" > /etc/shadow
      chmod 600 /etc/shadow
      chown 1000:1000 "$home"

      # Sessions get the pod's AME_ variables, the stack's packages and its gitconfig.
      # Nix's git reads its own prefix, not /etc/gitconfig, so GIT_CONFIG_SYSTEM points at the stack.
      mapfile -t session_env < <(env | grep -E '^(AME_[A-Z_]+|DISABLE_AUTOUPDATER)=')
      session_env+=(
        "PATH=$stack/env/bin:/bin"
        "GIT_CONFIG_SYSTEM=$stack/etc/gitconfig"
        "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
        "TERMINFO_DIRS=/share/terminfo"
        "LANG=C.UTF-8"
      )
      if [[ -f /run/ame/credentials/kubeconfig ]]; then
        session_env+=("KUBECONFIG=/run/ame/credentials/kubeconfig")
      fi
      as_user() {
        setpriv --reuid=1000 --regid=1000 --init-groups -- \
          env -i "HOME=$home" "USER=$login" "SHELL=/bin/bash" "''${session_env[@]}" "$@"
      }

      # Single-user Nix: the box user owns the /nix volume, and the identity's builders do the builds.
      mkdir -p /etc/nix
      ln -sfn "$stack/etc/nix/nix.conf" /etc/nix/nix.conf

      # Upper layers: Claude Code reads its managed scope from /etc/claude-code.
      ln -sfn "$stack/managed" /etc/claude-code
      # The secret files that run capture redacts.
      ln -sfn "$stack/etc/ame" /etc/ame

      # Personal layer: refresh the user scope on every start. The layer owns these paths,
      # so edits made in the box last until the next restart.
      as_user mkdir -p "$home/.claude"
      for f in settings.json CLAUDE.md; do
        if [[ -e $stack/user/$f ]]; then
          as_user install -m 644 "$stack/user/$f" "$home/.claude/$f"
        fi
      done
      skills=$home/.claude/skills
      if [[ -d $stack/user/skills ]]; then
        if [[ -e $skills && ! -L $skills ]]; then
          echo "ame: $skills is a directory, so the personal layer's skills are not linked" >&2
        else
          as_user ln -sfn "$stack/user/skills" "$skills"
        fi
      elif [[ -L $skills ]]; then
        as_user rm "$skills"
      fi
      # ~/.claude.json also holds the login, so merge the layer's MCP servers into it.
      # Servers that the user added by hand stay.
      cfg=$home/.claude.json
      # A broken file must not stop the box from starting, so warn and leave it.
      if [[ -s $cfg ]]; then
        # shellcheck disable=SC2016 # $m is a jq variable
        if merged=$(as_user jq --slurpfile m "$stack/user-mcp.json" '.mcpServers = (.mcpServers // {}) + $m[0].mcpServers' "$cfg"); then
          printf '%s\n' "$merged" | as_user tee "$cfg.ame-new" > /dev/null
          as_user mv "$cfg.ame-new" "$cfg"
        else
          echo "ame: $cfg is not valid JSON, so the personal layer's MCP servers are not added" >&2
        fi
      else
        as_user install -m 600 "$stack/user-mcp.json" "$cfg"
      fi

      # Agents reach GitHub only with the App token. A gh login from before the App would outlive it on
      # the home volume with a person's full rights, so remove it on every start.
      rm -f "$home/.config/gh/hosts.yml"
      # `gh auth setup-git` from then also reset git's helper list for GitHub and named a gh that no longer exists,
      # which hides the App's credential helper.
      for section in credential.https://github.com credential.https://gist.github.com; do
        as_user git config --file "$home/.gitconfig" --remove-section "$section" 2> /dev/null || true
      done

      # Host keys live on the home volume, so the box keeps its host identity across restarts.
      keys=$home/.ame/ssh-host
      mkdir -p "$keys"
      chmod 700 "$home/.ame" "$keys"
      if [[ ! -f $keys/ssh_host_ed25519_key ]]; then
        ssh-keygen -q -t ed25519 -N "" -f "$keys/ssh_host_ed25519_key"
      fi

      mkdir -p /etc/ssh /var/empty /run
      # The client side: the identity's hosts, with keys from /run/ame/credentials.
      ln -sfn "$stack/etc/ssh/ssh_config" /etc/ssh/ssh_config
      ln -sfn "$stack/etc/ssh/ssh_known_hosts" /etc/ssh/ssh_known_hosts
      cat > /etc/ssh/sshd_config <<EOF
      Port 22
      HostKey $keys/ssh_host_ed25519_key
      # ML-KEM only: clients without post-quantum key exchange fail closed.
      KexAlgorithms mlkem768x25519-sha256
      AuthorizedKeysFile $stack/etc/ssh/authorized_keys
      AllowUsers $login
      PermitRootLogin no
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PidFile /run/sshd.pid
      Subsystem sftp internal-sftp
      SetEnv ''${session_env[*]}
      EOF

      as_user tmux new-session -d -s main -c "$home"
      if [[ ''${AME_REMOTE_CONTROL:-false} == true ]]; then
        # Not $home: Claude Code never saves trust for a home directory, so after every restart
        # Remote Control would stop at the trust prompt. Trust for ~/work persists on the volume.
        work=$home/work
        as_user mkdir -p "$work"
        # --spawn worktree branches each session off a commit, so ~/work must be a repo with one.
        # git init and an empty commit leave any files already there untouched.
        [[ -e $work/.git ]] || as_user git init -q "$work"
        as_user git -C "$work" rev-parse -q --verify HEAD > /dev/null ||
          as_user git -C "$work" commit -q --allow-empty -m "Start the box's work repo"
        as_user tmux new-window -d -t main -n remote-control -c "$work" ${lib.getExe remoteControl}
      fi

      # The knowledge repo. An ~/km that exists stays as it is, whatever the mode: it may hold the only copy of local records.
      km_mode=''${AME_KM_MODE:-local}
      if [[ -e $home/km ]]; then
        if [[ $km_mode == off ]]; then
          echo "ame: KM is off. $home/km stays on the volume, and ame-km won't write to it"
        fi
      elif [[ $km_mode == git ]]; then
        # The first token can arrive minutes after the box starts, so retry until the clone works.
        # No prompt: a missing credential must fail and retry, not wait for a person at an unseen terminal.
        # main, not the remote's HEAD: an empty GitHub repo's HEAD names master, which the seed never makes.
        # shellcheck disable=SC2016 # the window's shell expands $AME_KM_REPO
        as_user tmux new-window -d -t main -n km-clone -c "$home" \
          bash -c 'until GIT_TERMINAL_PROMPT=0 git clone -q -b main "$AME_KM_REPO" km; do echo "ame: retrying the km clone in 30 seconds"; sleep 30; done'
      elif [[ $km_mode == local ]]; then
        # A failed init must not stop the box. ame-km status names the problem.
        as_user ${lib.getExe km.kmInit} "$home/km" || echo "ame: could not make a local $home/km" >&2
      fi

      exec "$(command -v sshd)" -D -e -f /etc/ssh/sshd_config
    '';
  };
  contents = with pkgs; [
    bashInteractive
    coreutils
    findutils
    gnugrep
    gnused
    gawk
    less
    which
    procps
    ncurses # terminfo for tmux and claude
    openssh
    tmux
    git
    # Reads the App token file on each call.
    github.gh
    # Every write to ~/km goes through ame-km. km-init seeds a new KM repo.
    km.ameKm
    km.kmInit
    handoff
    friction
    charter
    jq
    nix
    claude-code
    # The sidecar runs /bin/ame-tailscale.
    tailscaleSidecar
    # The minter pod runs /bin/ame-github-token-minter.
    github.minter
    dockerTools.binSh
    dockerTools.usrBinEnv
    dockerTools.caCertificates
    # The stacks, so every AME_STACK path the bundle names is in the image.
    (linkFarm "ame-stacks" (
      lib.mapAttrsToList (login: stack: {
        name = "ame/stacks/${login}";
        path = stack;
      }) stacks
    ))
  ];

  # Everything the box container runs. The seed copies this closure to the /nix volume.
  closure = pkgs.closureInfo {
    rootPaths = contents ++ [
      pkgs.tini
      entrypoint
    ];
  };

  # The box mounts a volume at /nix, so it builds with single-user Nix and keeps its store across
  # restarts. That volume hides the image's own store, so this init container copies the image's
  # closure into it and registers it, as the box user, who owns the store.
  nixSeed = pkgs.writeShellApplication {
    name = "ame-nix-seed";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.nix
      pkgs.util-linux
    ];
    text = ''
      target=''${1:-/mnt/nix}
      mkdir -p "$target/store" "$target/var/nix/gcroots"
      chown 1000:1000 "$target" "$target/store" "$target/var" "$target/var/nix" "$target/var/nix/gcroots"
      # A fresh volume can be world-writable (k3s's local-path makes 0777), and sshd then refuses every login,
      # because the authorized keys live in the store.
      chmod 755 "$target"
      # Nix wants a home that the user owns, and this container has no passwd entry to find one.
      seed_home=/tmp/ame-nix-seed
      mkdir -p "$seed_home"
      chown 1000:1000 "$seed_home"
      as_box() { setpriv --reuid=1000 --regid=1000 --clear-groups -- env USER=box HOME="$seed_home" "$@"; }

      # Copy each path under a temporary name first, so a stopped seed never leaves a partial store path.
      tmp=$target/.ame-seed
      rm -rf "$tmp"
      as_box mkdir "$tmp"
      while read -r path; do
        name=''${path#/nix/store/}
        [[ -e $target/store/$name ]] && continue
        as_box cp -a "$path" "$tmp/$name"
        # Moving a directory to a new parent rewrites its "..", which needs write access to it.
        if [[ -d $tmp/$name && ! -L $tmp/$name ]]; then
          as_box chmod u+w "$tmp/$name"
          as_box mv "$tmp/$name" "$target/store/$name"
          as_box chmod u-w "$target/store/$name"
        else
          as_box mv "$tmp/$name" "$target/store/$name"
        fi
      done < ${closure}/store-paths
      rmdir "$tmp"

      as_box nix-store --store "local?root=$(dirname "$target")" --load-db < ${closure}/registration
      # Garbage collection keeps the running image and may free the paths of older images.
      # The closure info itself is not in the closure, so root each path of it.
      roots=$target/var/nix/gcroots/ame-image
      rm -rf "$roots"
      as_box mkdir "$roots"
      while read -r path; do
        as_box ln -s "$path" "$roots/''${path#/nix/store/}"
      done < ${closure}/store-paths
    '';
  };
in
pkgs.dockerTools.buildLayeredImage {
  name = "ame-box";
  # The init container runs /bin/ame-nix-seed. It stays out of the closure that it copies.
  contents = contents ++ [ nixSeed ];
  extraCommands = ''
    mkdir -p tmp home etc
    chmod 1777 tmp
  '';
  config = {
    Entrypoint = [
      (lib.getExe pkgs.tini)
      "--"
      (lib.getExe entrypoint)
    ];
    Env = [ "PATH=/bin" ];
    ExposedPorts."22/tcp" = { };
  };
}
