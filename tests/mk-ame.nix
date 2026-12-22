# Checks for lib.mkAme against the fake stack in examples/stack.
{ pkgs, mkAme }:
let
  example = import ../examples/stack;
  ame =
    profile:
    mkAme (
      example
      // {
        inherit pkgs profile;
        tailscaleLoginServer = "https://hs.example.com";
        githubApp.appId = 7;
      }
    );
  homelab = ame "homelab";
  staging = ame "staging";
  demo = ame "demo";

  # The KM settings that user-a's box gets for the given identity settings.
  kmEnvFor =
    settings:
    let
      result = mkAme (
        example
        // {
          inherit pkgs;
          profile = "staging";
          githubApp.appId = 7;
          identities = example.identities // {
            user-a = removeAttrs example.identities.user-a [ "km" ] // settings;
          };
        }
      );
      box = pkgs.lib.findFirst (
        o: o.kind == "StatefulSet" && o.metadata.name == "box-user-a"
      ) null result.manifests;
      env = pkgs.lib.listToAttrs (
        map (e: pkgs.lib.nameValuePair e.name e.value) (pkgs.lib.head box.spec.template.spec.containers).env
      );
    in
    {
      mode = env.AME_KM_MODE or null;
      repo = env.AME_KM_REPO or null;
    };

  # Evaluation must fail for bad input. tryEval catches throw and assert, not type errors,
  # so these cases only use the throws that mkAme raises itself.
  fails = expr: !(builtins.tryEval (builtins.deepSeq expr expr)).success;
  withLayers =
    layers:
    mkAme (
      example
      // {
        inherit pkgs layers;
        profile = "homelab";
        githubApp.appId = 7;
      }
    );
in
assert fails (ame "prod").manifests;
assert fails
  (withLayers (
    example.layers
    // {
      company.mcpServers.local = {
        type = "stdio";
        command = "x";
      };
    }
  )).stacks.user-a.drvPath;
assert fails (withLayers { company = { }; }).stacks.user-a.drvPath;
# KM: git mode needs a repo, and only git mode takes one. kmRepo still works, as an alias.
assert fails (kmEnvFor {
  km.mode = "git";
});
assert fails (kmEnvFor {
  km = {
    mode = "local";
    repo = "https://github.com/user-a/km.git";
  };
});
assert fails (kmEnvFor {
  km.mode = "off";
  kmRepo = "https://github.com/user-a/km.git";
});
assert
  kmEnvFor { } == {
    mode = "local";
    repo = null;
  };
assert
  kmEnvFor { km.mode = "off"; } == {
    mode = "off";
    repo = null;
  };
assert
  kmEnvFor { kmRepo = "https://github.com/user-a/km.git"; } == {
    mode = "git";
    repo = "https://github.com/user-a/km.git";
  };
# An identity with an App installation needs the App.
assert fails
  (mkAme (
    example
    // {
      inherit pkgs;
      profile = "homelab";
    }
  )).manifests;
{
  mk-ame =
    pkgs.runCommand "check-mk-ame"
      {
        nativeBuildInputs = with pkgs; [
          git
          jq
        ];
        a = homelab.stacks.user-a;
        b = homelab.stacks.user-b;
        inherit (homelab) bundle imageRef;
        staging = staging.bundle;
        demo = demo.bundle;
      }
      ''
        set -euo pipefail
        check() { if ! jq -e "$2" "$1" > /dev/null; then echo "FAIL: $1: $2"; exit 1; fi; }

        # Upper layers render to the managed scope, the personal layer to the user scope.
        check $a/managed/managed-settings.json '.permissions.deny == ["Bash(gh pr merge:*)"]'
        check $a/managed/managed-settings.json '.permissions.allow == ["Bash(nix flake check:*)"]'
        check $a/managed/managed-settings.json '.availableModels == ["opus","sonnet"]'
        check $a/managed/managed-settings.json '.managedMcpServers.search.type == "http"'
        check $a/user/settings.json '.permissions.allow == ["Bash(rg:*)"]'
        check $a/user-mcp.json '.mcpServers.notes.command == "notes-mcp"'
        test -f $a/managed/.claude/skills/hello/SKILL.md
        grep -q "company engineering handbook" $a/managed/CLAUDE.md
        grep -q "repo's CLAUDE.md" $a/managed/CLAUDE.md
        # A bare "! cmd" does not stop a set -e script, so negate inside a subshell.
        (! grep -q "short answers" $a/managed/CLAUDE.md)
        grep -q "short answers" $a/user/CLAUDE.md

        # Packages from every layer, and mkForce in an upper layer beats the personal layer.
        test -x $a/env/bin/jq
        test -x $a/env/bin/rg
        grep -q "rebase = true" $a/etc/gitconfig
        grep -q "email = \"user-a@example.com\"" $a/etc/gitconfig
        grep -q "ssh-ed25519" $a/etc/ssh/authorized_keys

        # Run trailers: the SessionStart hook exports the run, and the stack's gitconfig adds the trailers.
        export HOME=$TMPDIR GIT_CONFIG_SYSTEM=$a/etc/gitconfig GIT_CONFIG_GLOBAL=/dev/null AME_STACK_HASH=stack-1
        hook=$(jq -r '.hooks.SessionStart[0].hooks[0].command' $a/managed/managed-settings.json)
        git init -q repo
        git -C repo commit -q --allow-empty -m "by hand"
        (! git -C repo log -1 --format=%B | grep -q AME-Run)
        mkdir -p $HOME/.claude/projects/p
        echo '{"type":"assistant","message":{"model":"claude-opus-5-5"}}' > $HOME/.claude/projects/p/run-1.jsonl
        echo '{"session_id":"run-1"}' | CLAUDE_ENV_FILE=$TMPDIR/claude-env $hook
        (
          . $TMPDIR/claude-env
          git -C repo commit -q --allow-empty -m "by an agent"
          git -C repo commit -q --allow-empty -m "co-authored" -m "Co-Authored-By: Claude Code <noreply@anthropic.com>"
          git -C repo commit -q --allow-empty --amend --no-edit
        )
        agent=$(git -C repo log -1 --skip=1 --format=%B)
        grep -qx "AME-Run: run-1" <<< "$agent"
        grep -qx "AME-Stack: stack-1" <<< "$agent"
        grep -qx "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" <<< "$agent"
        # A generic co-author gets the model's name, and an amend adds no duplicates.
        amended=$(git -C repo log -1 --format=%B)
        grep -qx "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" <<< "$amended"
        test "$(grep -c -i "^co-authored-by:" <<< "$amended")" = 1
        test "$(grep -c "^AME-Run: run-1$" <<< "$amended")" = 1
        # The post-commit hook logs each of the run's commits, the amend too, for its run record.
        test "$(wc -l < $TMPDIR/.local/state/ame/runs/run-1/commits)" = 3

        # Run capture runs when a turn stops and when the session ends, and redacts the files that the stack lists.
        check $a/managed/managed-settings.json '.hooks.Stop[0].hooks[0].command == .hooks.SessionEnd[0].hooks[0].command'
        check $a/managed/managed-settings.json '.hooks.Stop[0].hooks[0].command | endswith("/bin/ame-run-capture")'
        grep -qx '/run/ame/credentials/\*' $a/etc/ame/redact-sources
        grep -qx '/run/ame/github/token' $a/etc/ame/redact-sources

        # The merge guard blocks merges, approvals, protection changes and pushes to main, and lets other commands through.
        guard=$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[0].command' $a/managed/managed-settings.json)
        run() { jq -n --arg c "$1" '{tool_input: {command: $c}}' | $guard 2> /dev/null; }
        for c in "gh pr merge 10 --squash" "gh pr review 10 --approve" "bash -c 'gh pr merge 3'" \
          "gh api -X PUT repos/o/r/pulls/10/merge" "gh api repos/o/r/pulls/10/reviews -f event=APPROVE" \
          "gh api -X DELETE repos/o/r/rulesets/1" "gh api -X PUT repos/o/r/branches/main/protection" \
          "gh api graphql -f query='mutation { mergePullRequest(input: {}) { clientMutationId } }'" \
          "git push origin main" "git push origin HEAD:main" "git -C repo push -f origin +master"; do
          if run "$c"; then echo "FAIL: merge guard allowed: $c"; exit 1; fi
        done
        for c in "gh pr create --draft" "gh pr view 10" "git push -u origin docs/fix-main" "git pull origin main" "gh api repos/o/r/pulls/10"; do
          run "$c" || { echo "FAIL: merge guard blocked: $c"; exit 1; }
        done

        # The bulk-add guard runs on each Bash command too. The add-guard check covers its matcher.
        addguard=$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[1].command' $a/managed/managed-settings.json)
        if jq -n '{tool_input: {command: "git -C r add -A"}}' | $addguard 2> /dev/null; then echo "FAIL: add guard allowed git -C r add -A"; exit 1; fi
        jq -n '{tool_input: {command: "git add lib/foo.nix"}}' | $addguard

        # user-b has no team or personal layer, so it gets only the company layer.
        test ! -e $b/env/bin/jq
        test ! -e $b/user/CLAUDE.md
        check $b/managed/managed-settings.json '.permissions | has("allow") | not'

        # Bundle: the owner role and the exec policy with its binding, the minter's four objects, five objects per
        # identity on homelab, and the minter's Role and RoleBinding for user-a. No owner RBAC without OIDC.
        check $bundle '.kind == "List" and (.items | length) == 19'

        # The App token: the minter lives outside the box namespaces and writes only user-a's token.
        check $bundle '.items[] | select(.kind == "Namespace" and .metadata.name == "ame-system") | .metadata.labels."pod-security.kubernetes.io/enforce" == "restricted"'
        minter='.items[] | select(.kind == "Deployment" and .metadata.name == "github-token-minter") | .spec.template.spec.containers[0]'
        check $bundle "$minter | .command == [\"/bin/ame-github-token-minter\"]"
        check $bundle "$minter | .env | from_entries | .AME_GITHUB_APP_ID == \"7\" and (.AME_GITHUB_BOXES | fromjson) == [{namespace: \"u-user-a\", installation: 1, repositories: [\"ame\", \"km\"]}]"
        check $bundle '[.items[] | select(.kind == "Role" and .metadata.name == "github-token-minter") | .metadata.namespace] == ["u-user-a"]'
        check $bundle '.items[] | select(.kind == "Role" and .metadata.name == "github-token-minter") | [.rules[] | select(.verbs | index("get")) | .resourceNames] == [["github-token"]]'
        check $bundle '.items[] | select(.kind == "RoleBinding" and .metadata.name == "github-token-minter") | .subjects[0] == {kind: "ServiceAccount", name: "github-token-minter", namespace: "ame-system"}'
        check $bundle '[.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].env | from_entries | .AME_KM_REPO] == ["https://github.com/user-a/km.git", null]'
        check $bundle '[.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].env | from_entries | .AME_KM_MODE] == ["git", "local"]'

        # The km skill ships in the team layer, and the KM hook runs at session start.
        test -f $a/managed/.claude/skills/km/SKILL.md
        test -f $a/managed/.claude/skills/handoff/SKILL.md
        test -f $a/managed/.claude/skills/resume/SKILL.md
        grep -q "km skill" $a/managed/CLAUDE.md
        kmhook=$(jq -r '.hooks.SessionStart[0].hooks[1].command' $a/managed/managed-settings.json)
        # With KM off it says nothing. With a broken ~/km it names the problem, and it never fails the session.
        test -z "$(HOME=$TMPDIR/off AME_KM_MODE=off $kmhook < /dev/null)"
        mkdir -p $TMPDIR/broken/km
        HOME=$TMPDIR/broken AME_KM_MODE=local $kmhook < /dev/null | grep -q "not a git repo"
        grep -q 'helper = "/nix/store/.*/bin/ame-git-credential"' $a/etc/gitconfig
        grep -q "Host builder" $a/etc/ssh/ssh_config
        grep -q "ExampleHostKeyForTestsOnly" $a/etc/ssh/ssh_known_hosts
        test ! -s $b/etc/ssh/ssh_config
        grep -qx "builders = ssh-ng://nix-remote@builder .*" $a/etc/nix/nix.conf
        grep -qx "max-jobs = 0" $a/etc/nix/nix.conf
        (! grep -q builders $b/etc/nix/nix.conf)
        # The store volume, seeded by an init container from the same image.
        check $bundle '.items[] | select(.kind == "StatefulSet") | .spec.template.spec.initContainers[0].command == ["/bin/ame-nix-seed"]'
        check $bundle '.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].volumeMounts | any(.name == "nix" and .mountPath == "/nix")'

        # The box owner role: work in the box, but no Secrets and no writes that undo the isolation.
        role='.items[] | select(.kind == "ClusterRole" and .metadata.name == "ame-box-owner")'
        check $bundle "[$role | .rules[] | .resources[] | select(. == \"secrets\" or . == \"roles\" or . == \"rolebindings\" or . == \"serviceaccounts\")] == []"
        check $bundle "[$role | .rules[] | select(.resources | index(\"networkpolicies\")) | .verbs[]] | sort == [\"get\",\"list\",\"watch\"]"
        check $bundle "$role | any(.rules[]; (.resources | index(\"pods/exec\")) and (.verbs | sort) == [\"create\",\"get\"])"
        check $bundle '[.items[] | select(.kind == "RoleBinding" and .roleRef.kind == "ClusterRole") | .roleRef.name] == ["ame-box-owner","ame-box-owner"]'
        # Exec and attach reach only the box container, for everyone but cluster-admin, in box namespaces only.
        vap='.items[] | select(.kind == "ValidatingAdmissionPolicy")'
        check $bundle "$vap | .spec.matchConstraints.resourceRules == [{apiGroups: [\"\"], apiVersions: [\"v1\"], operations: [\"CONNECT\"], resources: [\"pods/exec\", \"pods/attach\"], scope: \"*\"}]"
        check $bundle "$vap | .spec.matchConstraints.namespaceSelector.matchLabels == {\"app.kubernetes.io/name\": \"ame-box\"}"
        check $bundle "$vap | .spec.failurePolicy == \"Fail\" and .spec.validations[0].expression == \"has(object.container) && object.container == 'box'\""
        check $bundle "[$vap | .spec.matchConditions[].expression] == [\"!('system:masters' in request.userInfo.groups)\"]"
        check $bundle '.items[] | select(.kind == "ValidatingAdmissionPolicyBinding") | .spec == {policyName: "ame-box-exec-box-only", validationActions: ["Deny"]}'
        check $bundle '[.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].name] == ["box", "box"]'

        # Per-identity egress: user-a's box reaches its build machine, user-b's doesn't.
        check $bundle '.items[] | select(.kind == "NetworkPolicy" and .metadata.namespace == "u-user-a") | .spec.egress[2].to[0].ipBlock.cidr == "192.168.1.1/32"'
        check $bundle '.items[] | select(.kind == "NetworkPolicy" and .metadata.namespace == "u-user-b") | (.spec.egress | length) == 2'
        # Credentials reach the box container only, read-only.
        check $bundle '.items[] | select(.kind == "StatefulSet") | .spec.template.spec.volumes[0].secret.secretName == "box-credentials"'
        check $bundle '[.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[1].volumeMounts // [] | map(.name) | index("credentials")] == [null, null]'
        check $bundle '[.items[] | select(.kind == "NetworkPolicy" and (.metadata.namespace | startswith("u-"))) | .spec.egress[1].to[0].ipBlock.except | index("10.0.0.0/8")] == [0, 0]'
        check $bundle '[.items[] | select(.kind == "Namespace") | .metadata.name] | sort == ["ame-system","u-user-a","u-user-b"]'
        check $bundle '[.items[] | select(.kind == "Namespace" and (.metadata.name | startswith("u-"))) | .metadata.labels."pod-security.kubernetes.io/enforce"] == ["baseline","baseline"]'
        check $bundle '.items[] | select(.kind == "RoleBinding" and .metadata.namespace == "u-user-a") | .subjects[0].name == "oidc:user-a"'
        check $bundle '.items[] | select(.kind == "RoleBinding" and .metadata.namespace == "u-user-b") | .subjects[0].name == "oidc:bee"'
        # The Tailscale sidecar, with the auth key and node key out of the box container.
        sidecar='.items[] | select(.kind == "StatefulSet" and .metadata.name == "box-user-a") | .spec.template.spec.containers[1]'
        check $bundle "$sidecar | .name == \"tailscale\" and .command == [\"/bin/ame-tailscale\"]"
        check $bundle "$sidecar | .env | from_entries | .AME_LOGIN == \"user-a\" and .AME_TAILSCALE_LOGIN_SERVER == \"https://hs.example.com\""
        check $bundle '.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].volumeMounts | map(.name) == ["home", "nix", "credentials", "github-token"]'
        check $bundle '.items[] | select(.kind == "StatefulSet") | .spec.volumeClaimTemplates | map(.metadata.name) == ["home", "nix", "tailscale-state"]'
        check $bundle ".items[] | select(.kind == \"StatefulSet\" and .metadata.name == \"box-user-a\") | .spec.template.spec.containers[0].env | from_entries | .AME_STACK == \"$a\" and .AME_REMOTE_CONTROL == \"true\""
        check $bundle "[.items[] | select(.kind == \"StatefulSet\") | .spec.template.spec.containers[0].image] == [\"$imageRef\", \"$imageRef\"]"
        check $staging '[.items[] | select(.kind == "ClusterRole" or (.kind == "RoleBinding" and .roleRef.kind == "ClusterRole") or (.kind | startswith("ValidatingAdmissionPolicy")))] | length == 0'
        # Staging boxes stay off the tailnet: fake identities must not join the owner's tailnet.
        check $staging '.items[] | select(.kind == "StatefulSet") | (.spec.template.spec.containers | length) == 1 and (.spec.volumeClaimTemplates | length) == 2'
        check $staging '.items[] | select(.kind == "StatefulSet") | .spec.template.spec.containers[0].env | from_entries | .AME_REMOTE_CONTROL == "false"'
        check $demo '.items[] | select(.kind == "StatefulSet") | (.spec.template.spec.containers | length) == 1 and (.spec.volumeClaimTemplates | length) == 2'

        touch $out
      '';
}
