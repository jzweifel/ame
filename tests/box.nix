# Runs user-a's box from the fake stack in Docker, with the environment that the
# bundle gives its StatefulSet, and checks it over SSH. Needs a Linux builder with KVM.
{ pkgs, mkAme }:
let
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  example = import ../examples/stack;
  ame = mkAme (
    example
    // {
      inherit pkgs;
      profile = "staging";
      githubApp.appId = 7;
      identities = example.identities // {
        user-a = example.identities.user-a // {
          sshKeys = [ keys.snakeOilEd25519PublicKey ];
          # No builder in the test, so the box builds locally.
          nixBuilders = [ ];
        };
      };
    }
  );
  # Runs in the box over SSH: the SessionStart hook as Claude Code would call it, then a commit.
  runTrailers = pkgs.writeText "run-trailers.sh" ''
    set -euo pipefail
    cd "$(mktemp -d)"
    hook=$(jq -r '.hooks.SessionStart[0].hooks[0].command' /etc/claude-code/managed-settings.json)
    echo '{"session_id":"run-1"}' | CLAUDE_ENV_FILE=$PWD/env "$hook"
    . ./env
    # The hook reads the model from the session's transcript.
    mkdir -p ~/.claude/projects/run-trailers
    echo '{"type":"assistant","message":{"model":"claude-opus-5-5"}}' > ~/.claude/projects/run-trailers/run-1.jsonl
    git init -q repo
    git -C repo commit -q --allow-empty -m test -m "Co-Authored-By: Claude Code <noreply@anthropic.com>"
    rm -r ~/.claude/projects/run-trailers
    msg=$(git -C repo log -1 --format=%B)
    grep -qx "AME-Run: run-1" <<< "$msg"
    grep -qx "AME-Stack: ''${AME_STACK_HASH:?}" <<< "$msg"
    [[ $(grep -i "^co-authored-by:" <<< "$msg") == "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" ]]
  '';
  # Runs in the box over SSH: a commit and a session that print two secrets, then the
  # SessionEnd hook as Claude Code would call it. The record must hold neither secret.
  runCapture = pkgs.writeText "run-capture.sh" ''
    set -euo pipefail
    cd "$(mktemp -d)"
    run=11111111-2222-4333-8444-555555555555
    settings=/etc/claude-code/managed-settings.json
    hook=$(jq -r '.hooks.SessionEnd[0].hooks[0].command' $settings)
    [[ $(jq -r '.hooks.Stop[0].hooks[0].command' $settings) == "$hook" ]]
    secret=$(sed -n 's/^token: //p' /run/ame/credentials/kubeconfig)
    token=$(cat /run/ame/github/token)
    git init -q repo
    AME_RUN=$run git -C repo commit -q --allow-empty -m change
    jq -nc --arg s "$secret" --arg t "$token" \
      '{type: "assistant", timestamp: "2026-12-18T10:00:00Z", message: {model: "m", content: [{type: "text", text: ("kube " + $s + " gh " + $t)}]}}' > t.jsonl
    jq -nc --arg p "$PWD/t.jsonl" --arg r "$run" '{hook_event_name: "SessionEnd", session_id: $r, transcript_path: $p, reason: "other"}' |
      AME_RUN_CAPTURE_FOREGROUND=1 "$hook"
    if [[ ''${AME_KM_MODE:-} == off ]]; then
      [[ ! -e ~/km && ! -e ~/.local/state/ame/runs/$run ]]
      exit 0
    fi
    rec=~/km/runs/$run.md
    grep -qx 'redaction: ok' "$rec"
    if [[ -n ''${AME_REV:-} ]]; then grep -qx "ame: $AME_REV" "$rec"; fi
    grep -qx 'end_reason: other' "$rec"
    grep -qF '[REDACTED:ame-kubeconfig]' "$rec"
    grep -qF '[REDACTED:ame-token]' "$rec"
    ! grep -qF "$secret" "$rec"
    ! grep -qF "$token" "$rec"
    grep -q "sha: $(git -C repo rev-parse HEAD)" "$rec"
    [[ $(git -C ~/km log -1 --format=%s) == "Record run $run" ]]
  '';
  # Runs in the box over SSH: one run hands off with the handoff skill's helper, and a
  # second run reads the note and records a reject, as the resume skill does.
  handoff = pkgs.writeText "handoff.sh" ''
    set -euo pipefail
    test -f /etc/claude-code/.claude/skills/handoff/SKILL.md
    test -f /etc/claude-code/.claude/skills/resume/SKILL.md
    charter=37-handoff-resume
    # Friction: a dry run, as there is no GitHub here, and a refusal of the mounted kubeconfig's secret.
    [[ $(AME_RUN=r1 ame-friction --repo o/r --dry-run "Slow test") == "would file: Friction: Slow test" ]]
    AME_RUN=r1 ame-friction --repo o/r --dry-run "Leaked $(sed -n 's/^token: //p' /run/ame/credentials/kubeconfig)" && exit 1
    [[ $? == 3 ]]
    if [[ ''${AME_KM_MODE:-} == off ]]; then
      AME_RUN=r1 ame-handoff context $charter && exit 1
      [[ $? == 5 ]]
      exit 0
    fi
    sed 's/^state: ""/state: Built the skills/; s/^next_move: ""/next_move: Run the box test/' ~/km/templates/handoff.md |
      AME_RUN=r1 ame-handoff note $charter
    grep -q 'next_move: Run the box test' <<< "$(AME_RUN=r2 ame-handoff context $charter)"
    AME_RUN=r2 ame-handoff verdict $charter 1 reject --gap 'Missed the failing test'
    grep -qx 'verdict: reject' ~/km/handoffs/$charter/1-r1.verdict-r2.yaml
    [[ $(git -C ~/km log -1 --format=%B | grep '^AME-Run:') == 'AME-Run: r2' ]]
    # The verdict log counts it, and every handoff has a valid verdict.
    grep -qx 'with a valid verdict: 1 (approved 0, rejected 1)' <<< "$(ame-handoff log --check)"
  '';
  # Runs in the box over SSH: the charter generator drafts a charter from an issue that a fake
  # gh serves, as there is no GitHub here.
  charterGen = pkgs.writeText "charter.sh" ''
    set -euo pipefail
    cd "$(mktemp -d)"
    mkdir bin
    printf '#!%s\n' "$(command -v bash)" > bin/gh
    echo 'echo "{\"number\": 47, \"title\": \"Charter generator\", \"body\": \"## Goal\\n\\nDraft charters.\\n\\n## Constraints\\n\\n- Stay a draft.\", \"author\": {\"login\": \"someone\"}}"' >> bin/gh
    chmod +x bin/gh
    PATH=$PWD/bin:$PATH AME_RUN=r1 ame-charter new --issue 47 --repo o/r
    f=~/km/charters/47-charter-generator.md
    grep -qx 'status: draft' $f
    grep -qx 'goal: "Draft charters."' $f
    [[ $(git -C ~/km log -1 --format=%s) == 'Draft charter 47-charter-generator' ]]
  '';
  dockerEnv = pkgs.writeText "docker-env.jq" ''
    .items[]
    | select(.kind == "StatefulSet" and .metadata.name == "box-user-a")
    | .spec.template.spec.containers[0].env[]
    | "-e \(.name)=\(.value)"
  '';
in
pkgs.testers.runNixOSTest {
  name = "ame-box";
  nodes.machine = {
    virtualisation = {
      docker.enable = true;
      diskSize = 12288;
      memorySize = 2048;
    };
    environment.systemPackages = [ pkgs.jq ];
  };
  testScript = ''
    machine.wait_for_unit("docker.service")
    machine.succeed("docker load < ${ame.image}")
    machine.succeed(
      "install -Dm600 ${keys.snakeOilEd25519PrivateKey} /root/.ssh/id_ed25519",
      "docker volume create home",
      "docker volume create nix",
      # k3s's local-path provisioner makes new volumes world-writable.
      "chmod 777 $(docker volume inspect -f '{{.Mountpoint}}' nix)",
      "mkdir -p /creds && printf 'apiVersion: v1\\ntoken: kubeSecretForTheBoxTest0123\\n' > /creds/kubeconfig",
      "mkdir -p /github && echo -n ghs_first > /github/token",
      # A gh login left from before the App.
      "docker run --rm -v home:/home/user-a --entrypoint /bin/sh ${ame.imageRef} -c 'mkdir -p /home/user-a/.config/gh && echo oauth > /home/user-a/.config/gh/hosts.yml && printf \"[user]\\n\\tsigningkey = mine\\n[credential \\\"https://github.com\\\"]\\n\\thelper =\\n\\thelper = !/bin/.gh-wrapped auth git-credential\\n\" > /home/user-a/.gitconfig && chown -R 1000:1000 /home/user-a'",
    )

    # extra comes after the bundle's env, so it overrides it: docker keeps the last -e for a name.
    def start(extra=""):
        env = machine.succeed("jq -r -f ${dockerEnv} ${ame.bundle}").split()
        # As the StatefulSet's init container does. Docker would copy the image's /nix into an empty volume, so seed it first.
        machine.succeed("docker run --rm -v nix:/mnt/nix --entrypoint /bin/ame-nix-seed ${ame.imageRef}")
        machine.succeed(
            "docker run -d --name box -p 2222:22 -v home:/home/user-a -v nix:/nix -v /creds:/run/ame/credentials:ro -v /github:/run/ame/github:ro "
            + " ".join(env) + f" {extra} ${ame.imageRef}"
        )
        machine.wait_until_succeeds(f"{ssh} true", timeout=60)

    ssh_args = "-p 2222 -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/root/known user-a@localhost"
    # ssh makes its stdin, the driver's console, non-blocking, which can drop a command's output and hang the test.
    ssh = f"ssh -n {ssh_args}"
    start()

    with subtest("the session runs as the identity, with the stack's packages and gitconfig"):
        assert machine.succeed(f"{ssh} whoami").strip() == "user-a"
        machine.succeed(f"{ssh} command -v jq rg claude gh tmux")
        assert machine.succeed(f"{ssh} git config user.email").strip() == "user-a@example.com"
        assert machine.succeed(f"{ssh} 'echo $AME_PROFILE'").strip() == "staging"
        machine.succeed(f"{ssh} claude --version")

    with subtest("the identity's ssh client settings and credentials reach the session"):
        machine.succeed(f"{ssh} grep -q 'Host builder' /etc/ssh/ssh_config")
        machine.succeed(f"{ssh} 'ssh -G builder | grep -qx \"identityfile /run/ame/credentials/builder-key\"'")
        machine.succeed(f"{ssh} grep -q ExampleHostKeyForTestsOnly /etc/ssh/ssh_known_hosts")
        assert machine.succeed(f"{ssh} 'echo $KUBECONFIG'").strip() == "/run/ame/credentials/kubeconfig"
        machine.succeed(f"{ssh} cat /run/ame/credentials/kubeconfig")

    with subtest("single-user Nix builds into the box's own store, and garbage collection keeps the image"):
        assert machine.succeed(f"{ssh} stat -c %U /nix/store").strip() == "user-a"
        # Docker's seccomp profile refuses the user namespaces that the build sandbox needs. A pod allows them.
        build = "nix build --impure --option sandbox false --no-link --print-out-paths --expr 'derivation { name = \\\"t\\\"; system = builtins.currentSystem; builder = \\\"/bin/sh\\\"; args = [ \\\"-c\\\" \\\"echo hi > \\$out\\\" ]; }'"
        out = machine.succeed(f"{ssh} \"{build}\"").strip()
        machine.succeed(f"{ssh} grep -qx hi {out}")
        machine.succeed(f"{ssh} nix-store --gc")
        machine.succeed(f"{ssh} claude --version")
        machine.succeed(f"{ssh} 'nix-store --verify-path $(readlink -f $(command -v claude))'")

    with subtest("gh and git use the current App token, and no gh login survives a start"):
        machine.fail(f"{ssh} test -e .config/gh/hosts.yml")
        # gh's helper entries go, and the person's own settings stay.
        machine.fail(f"{ssh} git config --global --get-regexp '^credential'")
        assert machine.succeed(f"{ssh} git config --global user.signingkey").strip() == "mine"
        machine.succeed(f"{ssh} stat -c %a /nix | grep -x 755")
        # No network here, so the knowledge repo clone keeps retrying in its own window.
        machine.succeed(f"{ssh} tmux list-windows -t main | grep km-clone")
        assert machine.succeed(f"{ssh} gh auth token").strip() == "ghs_first"
        fill = f"{ssh} 'printf \"protocol=https\\nhost=github.com\\n\" | git credential fill'"
        assert "password=ghs_first" in machine.succeed(fill)
        # The minter rewrites the file. The next call sees the new token without a restart.
        machine.succeed("echo -n ghs_second > /github/token")
        assert machine.succeed(f"{ssh} gh auth token").strip() == "ghs_second"
        assert "password=ghs_second" in machine.succeed(fill)

    with subtest("Claude Code sees the managed and user scopes"):
        machine.succeed(f"{ssh} test -f /etc/claude-code/managed-settings.json")
        machine.succeed(f"{ssh} test -f /etc/claude-code/.claude/skills/hello/SKILL.md")
        machine.succeed(f"{ssh} grep -q 'short answers' .claude/CLAUDE.md")
        machine.succeed(f"{ssh} jq -e '.mcpServers.notes' .claude.json")

    with subtest("tmux is ready, and Remote Control is off on staging"):
        machine.succeed(f"{ssh} tmux has-session -t main")
        machine.fail(f"{ssh} tmux list-windows -t main | grep remote-control")

    with subtest("a commit in a Claude Code session gets the run trailers"):
        machine.succeed(f"ssh {ssh_args} bash -s < ${runTrailers}")

    with subtest("sshd offers only ML-KEM key exchange"):
        machine.fail(f"{ssh} -o KexAlgorithms=curve25519-sha256 true")

    with subtest("a restart keeps the home volume and the host key"):
        machine.succeed(f"{ssh} 'echo kept > notes.txt'")
        machine.succeed(f"{ssh} 'jq \".kept = true\" .claude.json > c && mv c .claude.json'")
        machine.succeed("docker rm -f box")
        start()
        machine.succeed(f"{ssh} grep -q kept notes.txt")
        machine.succeed(f"{ssh} \"jq -e '.kept and .mcpServers.notes' .claude.json\"")
        machine.succeed("ssh-keygen -F '[localhost]:2222' -f /root/known")

    # The bundle gives user-a git mode. Docker keeps the last -e for a name, so extra env picks the other modes.
    kmhook = f"{ssh} 'jq -r .hooks.SessionStart[0].hooks[1].command /etc/claude-code/managed-settings.json | sh'"

    with subtest("KM off: no ~/km, ame-km writes nothing, and run capture is skipped"):
        machine.succeed("docker rm -f box")
        # A clone that git mode stopped mid-way could leave a partial ~/km.
        machine.succeed("docker run --rm -v home:/home/user-a --entrypoint /bin/sh ${ame.imageRef} -c 'rm -rf /home/user-a/km'")
        start("-e AME_KM_MODE=off -e AME_KM_REPO=")
        machine.fail(f"{ssh} test -e km")
        machine.fail(f"{ssh} tmux list-windows -t main | grep km-clone")
        machine.succeed(f"{ssh} 'AME_RUN=r1 ame-km write runs/r1.md <<< x; test $? -eq 5'")
        assert machine.succeed(kmhook).strip() == ""
        machine.succeed(f"ssh {ssh_args} bash -s < ${runCapture}")
        machine.succeed(f"ssh {ssh_args} bash -s < ${handoff}")

    with subtest("KM local: ~/km comes from the template, ame-km commits without a remote, and a run leaves a redacted record"):
        machine.succeed("docker rm -f box")
        # The deploy passes the ame commit as AME_REV.
        start("-e AME_KM_MODE=local -e AME_KM_REPO= -e AME_REV=0123456789abcdef")
        machine.succeed(f"{ssh} \"grep -q 'ame: 0123456789abcdef' km/.ame-km.yaml\"")
        assert machine.succeed(f"{ssh} stat -c %U km km/.git").split() == ["user-a", "user-a"]
        assert machine.succeed(f"{ssh} git -C km symbolic-ref --short HEAD").strip() == "main"
        machine.succeed(f"{ssh} \"grep -qx 'mode: local' km/.ame-km.yaml\"")
        machine.succeed(f"{ssh} test -f km/templates/charter.md")
        machine.succeed(f"{ssh} 'AME_RUN=r1 ame-km write runs/r1.md <<< record'")
        assert machine.succeed(f"{ssh} git -C km rev-list --count HEAD").strip() == "2"
        machine.succeed(f"{ssh} 'git -C km log -1 --format=%B | grep -qx \"AME-Run: r1\"'")
        machine.succeed(f"{ssh} 'AME_RUN=r1 ame-km write runs/r2.md <<< x; test $? -eq 3'")
        machine.succeed(f"{ssh} 'ame-km status | grep -q \"local, not backed up\"'")
        assert machine.succeed(kmhook).strip() == ""
        machine.succeed(f"ssh {ssh_args} bash -s < ${runCapture}")
        machine.succeed(f"ssh {ssh_args} bash -s < ${handoff}")
        machine.succeed(f"ssh {ssh_args} bash -s < ${charterGen}")

    with subtest("a box never touches an existing ~/km, whatever the mode"):
        machine.succeed("docker rm -f box")
        start("-e AME_KM_MODE=off -e AME_KM_REPO=")
        assert machine.succeed(f"{ssh} git -C km rev-list --count HEAD").strip() == "6"
        machine.succeed(f"{ssh} 'ame-km status; test $? -eq 5'")
        machine.succeed("docker rm -f box")
        # Git mode with a local ~/km: no clone, and the hook tells the session to adopt.
        start()
        machine.fail(f"{ssh} tmux list-windows -t main | grep km-clone")
        assert machine.succeed(f"{ssh} git -C km rev-list --count HEAD").strip() == "6"
        assert "ame-km adopt" in machine.succeed(kmhook)

    # Remote Control can't sign in here, so check where it runs: a home directory's trust is never saved.
    with subtest("Remote Control runs in ~/work, owned by the identity"):
        machine.succeed("docker rm -f box")
        start("-e AME_REMOTE_CONTROL=true")
        machine.wait_until_succeeds(f"{ssh} tmux list-windows -t main | grep remote-control", timeout=30)
        path = machine.succeed(f"{ssh} \"tmux display -p -t main:remote-control '#{{pane_current_path}}'\"").strip()
        assert path == "/home/user-a/work", path
        assert machine.succeed(f"{ssh} stat -c %U work work/.git").split() == ["user-a", "user-a"]

    with subtest("~/work is a git repo with a commit, and a restart keeps its history"):
        machine.succeed(f"{ssh} git -C work rev-parse --verify HEAD")
        machine.succeed(f"{ssh} 'echo kept > work/notes.txt && git -C work commit -q --allow-empty -m second'")
        machine.succeed("docker rm -f box")
        start("-e AME_REMOTE_CONTROL=true")
        assert machine.succeed(f"{ssh} git -C work rev-list --count HEAD").strip() == "2"
        machine.succeed(f"{ssh} grep -q kept work/notes.txt")
  '';
}
