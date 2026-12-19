# The deploy command for one mkAme result: loads the box image into the cluster's
# container runtime, applies Secrets decrypted from sops files, applies the bundle,
# and waits for every box to roll out. It runs on the machine that drives the deploy,
# so pkgs is that machine's nixpkgs, which may differ from the cluster's.
{
  pkgs,
  # The result of lib.mkAme.
  ame,
  # sops files that each decrypt to Kubernetes manifests, usually Secrets. They are
  # decrypted in memory and piped to kubectl, so plaintext never reaches the store or disk.
  # Give Secret values as base64 data, not stringData, which kubectl apply reports as changed on every deploy.
  secrets ? [ ],
  # Default flags, so a consumer's `nix run .#deploy` needs none, for example
  # [ "--load" "k3s" "--ssh" "admin@ame0" ]. Flags given on the command line come after these.
  defaultFlags ? [ ],
  # A shell command that prints a new one-time Tailscale auth key, for example
  # "ssh root@hs headscale preauthkeys create --user 2 --expiration 1h -o json | jq -r .key".
  # The deploy runs it, with AME_LOGIN set, for each box whose namespace has no tailscale-auth
  # Secret yet, and stores the key there. The key never reaches the store or disk.
  # Delete a box's Secret to give it a new key, for example after its tailscale-state volume is lost.
  tailscaleAuthKeyCommand ? null,
}:
let
  inherit (pkgs) lib;

  statefulSets = map (m: "${m.metadata.namespace}/${m.metadata.name}") (
    lib.filter (m: m.kind == "StatefulSet") ame.manifests
  );

  # containerd names an image without a registry docker.io/library/<name>.
  containerdRef = "docker.io/library/${ame.imageRef}";

  logins = map (id: id.login) (lib.attrValues ame.identities);
in
pkgs.writeShellApplication {
  name = "ame-deploy";
  runtimeInputs = with pkgs; [
    coreutils
    gnugrep
    gzip
    jq
    kubectl
    openssh
    sops
  ];
  text = ''
    usage() {
      cat <<EOF
    Usage: ame-deploy [options]

    Deploys the ${ame.profile.name} bundle (image ${ame.imageRef}).

    Image:
      --load k3s        Import the image with 'k3s ctr images import' on the k3s node.
                        The node is this machine, or the --ssh host.
      --load nerdctl    Load the image with 'nerdctl --namespace k8s.io load', as on Rancher Desktop.
      --load docker     Load the image with 'docker load'.
      --load none       Skip the image, for a node that already has it.
      --ssh USER@HOST   The k3s node for --load k3s. It needs sudo without a password.

    Cluster:
      --context CTX     The kubectl context. Without it, --load k3s runs 'k3s kubectl' on
                        the node, and the other modes use the current context.

    Boxes:
      --rev SHA         The ame commit that this deploy comes from. Each box gets it as AME_REV,
                        and records it in run records and in a new local ~/km. The image stays
                        the same. The default is \$AME_DEPLOY_REV, then the flake's own commit,
                        if it knows one.

    Other:
      --dry-run        Check that the cluster is reachable and that it knows every kind in
                        the bundle. Loads no image and changes nothing.
      --no-wait         Don't wait for the boxes to roll out.
      --timeout DUR     How long to wait for each box (default 5m).
      -h, --help        Show this help.
    EOF
    }

    load="" ssh_host="" context="" dry_run=false wait=true timeout=5m
    rev=''${AME_DEPLOY_REV:-${lib.optionalString (ame.rev != null) ame.rev}}
    set -- ${lib.escapeShellArgs defaultFlags} "$@"
    while (($#)); do
      case $1 in
        --load) load=''${2:?--load needs a mode}; shift 2 ;;
        --ssh) ssh_host=''${2:?--ssh needs USER@HOST}; shift 2 ;;
        --context) context=''${2:?--context needs a name}; shift 2 ;;
        --dry-run) dry_run=true; shift ;;
        --no-wait) wait=false; shift ;;
        --timeout) timeout=''${2:?--timeout needs a duration}; shift 2 ;;
        --rev) rev=''${2:?--rev needs a commit}; shift 2 ;;
        -h | --help) usage; exit 0 ;;
        *) echo "ame-deploy: unknown option $1" >&2; usage >&2; exit 2 ;;
      esac
    done

    case $load in
      k3s | nerdctl | docker | none) ;;
      "") echo "ame-deploy: choose an image target with --load" >&2; exit 2 ;;
      *) echo "ame-deploy: unknown --load mode $load" >&2; exit 2 ;;
    esac
    if [[ -n $rev && ! $rev =~ ^[0-9a-f]{7,64}(-dirty)?$ ]]; then
      echo "ame-deploy: --rev takes a commit SHA, not $rev" >&2
      exit 2
    fi
    if [[ -n $ssh_host && $load != k3s ]]; then
      echo "ame-deploy: --ssh only works with --load k3s" >&2
      exit 2
    fi

    # Runs k3s on the node as root. -n keeps sudo from waiting on a password prompt.
    on_node() {
      if [[ -n $ssh_host ]]; then
        ssh -o BatchMode=yes "$ssh_host" sudo -n k3s "$@"
      elif ((EUID == 0)); then
        k3s "$@"
      else
        sudo -n k3s "$@"
      fi
    }

    kube() {
      if [[ -n $context ]]; then
        kubectl --context "$context" "$@"
      elif [[ $load == k3s ]]; then
        on_node kubectl "$@"
      else
        kubectl "$@"
      fi
    }

    # The commit goes into each box's environment at apply time, so a new commit that leaves
    # the image alone doesn't rebuild it.
    bundle() {
      if [[ -z $rev ]]; then
        cat ${ame.bundle}
        return
      fi
      jq --arg rev "$rev" '
        .items |= map(
          if .kind == "StatefulSet" then
            .spec.template.spec.containers |= map(
              if .name == "box" then .env = ([.env[] | select(.name != "AME_REV")] + [{name: "AME_REV", value: $rev}]) else . end)
          else . end)' ${ame.bundle}
    }

    # The archive is gzipped, and ctr import only takes a plain tar, so every loader gets one.
    image() { gzip -dc ${ame.image}; }

    if $dry_run; then
      echo "ame-deploy: dry run, skipping the image"
    else
      case $load in
        k3s)
          # Not grep -q: it exits on the first match, and under pipefail ctr's SIGPIPE would fail the test.
          if on_node ctr images ls -q < /dev/null | grep -xF ${lib.escapeShellArg containerdRef} > /dev/null; then
            echo "ame-deploy: the node already has ${ame.imageRef}"
          else
            echo "ame-deploy: importing ${ame.imageRef} into k3s"
            image | on_node ctr images import -
          fi
          ;;
        nerdctl) echo "ame-deploy: loading ${ame.imageRef} with nerdctl"; image | nerdctl --namespace k8s.io load ;;
        docker) echo "ame-deploy: loading ${ame.imageRef} with docker"; image | docker load ;;
        none) ;;
      esac
    fi

    apply=(apply -f -)
    if $dry_run; then
      # A server-side dry run would reject a first deploy, because the namespaces don't exist yet.
      apply+=(--dry-run=client)
      kube version < /dev/null
    fi

    ${lib.optionalString (secrets != [ ]) ''
      # The Secrets go into namespaces that the bundle makes, so a first deploy needs those first.
      echo "ame-deploy: applying the namespaces"
      jq '.items |= map(select(.kind == "Namespace"))' ${ame.bundle} | kube "''${apply[@]}"
    ''}
    ${lib.concatMapStrings (f: ''
      echo "ame-deploy: applying ${baseNameOf f}"
      sops --decrypt ${lib.escapeShellArg "${f}"} | kube "''${apply[@]}"
    '') secrets}

    echo "ame-deploy: applying the ${ame.profile.name} bundle"
    bundle | kube "''${apply[@]}"

    ${lib.optionalString (ame.profile.tailscale && tailscaleAuthKeyCommand != null) ''
      for login in ${lib.escapeShellArgs logins}; do
        ns=u-$login
        # Not grep -q, as above. A failed lookup counts as no Secret, and the create below then fails too.
        if kube get secret tailscale-auth --namespace "$ns" --ignore-not-found -o name < /dev/null | grep . > /dev/null; then
          continue
        fi
        if $dry_run; then
          echo "ame-deploy: would make a Tailscale auth key for box-$login"
          continue
        fi
        echo "ame-deploy: making a Tailscale auth key for box-$login"
        key=$(AME_LOGIN=$login bash -c ${lib.escapeShellArg tailscaleAuthKeyCommand} < /dev/null)
        if [[ -z $key ]]; then
          echo "ame-deploy: the Tailscale auth key command printed nothing for box-$login" >&2
          exit 1
        fi
        printf '%s' "$key" | kube create secret generic tailscale-auth --namespace "$ns" --from-file=authkey=/dev/stdin
      done
    ''}

    if $dry_run || ! $wait; then
      exit 0
    fi
    for sts in ${lib.escapeShellArgs statefulSets}; do
      kube rollout status statefulset "''${sts#*/}" --namespace "''${sts%%/*}" --timeout "$timeout" < /dev/null
    done
  '';
}
