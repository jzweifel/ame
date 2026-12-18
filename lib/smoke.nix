# The smoke test for one mkAme result: deploys it, waits for one box to be Ready, and checks
# that the box runs the pinned Claude Code and the managed settings rendered for its identity.
# It prints one JSON line on stdout, so a script or a run record can keep the result.
# Everything else goes to stderr.
{
  pkgs,
  # The result of lib.mkAme.
  ame,
  # The deploy command for the same result, from lib.mkDeploy.
  deploy,
  # The identity whose box to check when --identity is not given.
  defaultIdentity,
}:
let
  inherit (pkgs) lib;

  logins = map (id: id.login) (lib.attrValues ame.identities);

  # The managed settings each box should have, as rendered from its identity's layers.
  expectedSettings = lib.concatMapStrings (login: ''
    ${lib.escapeShellArg login}) expected=${ame.stacks.${login}}/managed/managed-settings.json ;;
  '') logins;
in
pkgs.writeShellApplication {
  name = "ame-smoke";
  runtimeInputs = with pkgs; [
    coreutils
    jq
    kubectl
  ];
  text = ''
    usage() {
      cat <<EOF
    Usage: ame-smoke --context CTX [--identity LOGIN]

    Deploys the ${ame.profile.name} bundle, waits for one box to be Ready, and checks that it runs
    Claude Code ${ame.claudeCodeVersion} and the managed settings rendered for its identity.
    Prints one JSON line.

      --context CTX      The kubectl context. Required, so the test never runs against
                         whatever context happens to be current.
      --identity LOGIN   The box to check (default ${defaultIdentity}). One of: ${lib.concatStringsSep ", " logins}.
      -h, --help         Show this help.

    Exit status: 0 pass, 1 deploy failure, 2 timeout, 3 wrong Claude Code version,
    4 layer mismatch, 64 bad arguments.
    EOF
    }

    context="" identity=${lib.escapeShellArg defaultIdentity}
    got_version="" started=$SECONDS

    # Prints the result line and exits with its status.
    finish() {
      jq -nc \
        --arg result "$1" --argjson exit "$2" --arg detail "''${3:-}" \
        --arg context "$context" --arg identity "$identity" \
        --arg image ${lib.escapeShellArg ame.imageRef} \
        --arg want ${lib.escapeShellArg ame.claudeCodeVersion} --arg got "$got_version" \
        --argjson seconds $((SECONDS - started)) \
        '{result: $result, exit: $exit, context: $context, identity: $identity, image: $image,
          claude_code: {want: $want, got: $got}, seconds: $seconds}
         + (if $detail == "" then {} else {detail: $detail} end)'
      exit "$2"
    }

    while (($#)); do
      case $1 in
        --context) context=''${2:-}; shift; shift || true ;;
        --identity) identity=''${2:-}; shift; shift || true ;;
        -h | --help) usage >&2; exit 0 ;;
        *) usage >&2; finish usage 64 "unknown option $1" ;;
      esac
    done
    if [[ -z $context ]]; then
      usage >&2
      finish usage 64 "--context is required"
    fi
    case $identity in
      ${expectedSettings}
      *) finish usage 64 "no identity $identity in this bundle" ;;
    esac

    ns=u-$identity
    pod=box-$identity-0
    kube() { kubectl --context "$context" --namespace "$ns" "$@" < /dev/null; }

    # The smoke test waits on its own deadline, so a slow box counts as a timeout, not a deploy failure.
    if ! ${lib.getExe deploy} --context "$context" --no-wait >&2; then
      finish deploy_failed 1
    fi

    # Rollout status waits for the pod from this deploy, not a Ready pod from the last one.
    deadline=$((SECONDS + 300))
    if ! kube rollout status statefulset "box-$identity" --timeout "$((deadline - SECONDS))s" >&2 \
      || ! kube wait --for=condition=Ready "pod/$pod" --timeout "$((deadline > SECONDS ? deadline - SECONDS : 1))s" >&2; then
      finish timeout 2 "box-$identity was not Ready within 300 s"
    fi

    # claude --version prints the version first, for example "2.1.3 (Claude Code)".
    if ! out=$(kube exec "$pod" -c box -- claude --version); then
      finish wrong_version 3 "claude --version failed in $pod"
    fi
    got_version=''${out%% *}
    if [[ $got_version != ${lib.escapeShellArg ame.claudeCodeVersion} ]]; then
      finish wrong_version 3
    fi

    # jq -S sorts the keys, so only a change in content counts as a mismatch.
    if ! actual=$(kube exec "$pod" -c box -- cat /etc/claude-code/managed-settings.json | jq -S .); then
      finish layer_mismatch 4 "could not read /etc/claude-code/managed-settings.json in $pod"
    fi
    if [[ $actual != "$(jq -S . "$expected")" ]]; then
      finish layer_mismatch 4 "/etc/claude-code/managed-settings.json differs from $expected"
    fi

    finish pass 0
  '';
}
