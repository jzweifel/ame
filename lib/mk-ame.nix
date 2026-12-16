# lib.mkAme: identities + layers + profile -> rendered stacks and a
# Kubernetes manifest bundle with one box per identity.
{ lib }:
let
  renderClaudeCode = import ./claude-code.nix { inherit lib; };

  profiles = {
    homelab = {
      oidc = true;
      remoteControl = true;
      tailscale = true;
    };
    # Staging host: fake identities, nothing signs in to Claude, cluster-admin kubeconfig.
    # No tailnet, so fake identities never join the owner's tailnet.
    staging = {
      oidc = false;
      remoteControl = false;
      tailscale = false;
    };
    # Rancher Desktop on a laptop: no tailnet, reach boxes with port-forward.
    demo = {
      oidc = false;
      remoteControl = true;
      tailscale = false;
    };
  };
in
{
  # The nixpkgs to build stacks and the box image with. Use the cluster's architecture,
  # and allow the unfree claude-code package.
  pkgs,
  # Identity definitions keyed by GitHub login (see ./identity.nix).
  identities,
  # Layer modules (see ./layer.nix): { company; org.<name>; team.<name>; personal.<login>; }.
  # Each value is anything lib.evalModules accepts: a path, an attribute set or a function.
  layers,
  # One of the profile names above.
  profile,
  homeSize ? "20Gi",
  # The box's Nix store. Builds come back here from the builders, so keep it apart from home.
  nixSize ? "40Gi",
  # Must match ame.host.oidc.usernamePrefix on the host.
  oidcUsernamePrefix ? "oidc:",
  # The tailnet's control server, for example a headscale URL. null means Tailscale's own.
  tailscaleLoginServer ? null,
}:
let
  profileConfig =
    profiles.${profile}
      or (throw "ame: unknown profile \"${profile}\". Use one of: ${lib.concatStringsSep ", " (lib.attrNames profiles)}");

  ids =
    (lib.evalModules {
      modules = [
        {
          options.identities = lib.mkOption {
            type = lib.types.attrsOf (lib.types.submodule ./identity.nix);
          };
          config.identities = identities;
        }
      ];
    }).config.identities;

  pick =
    kind: name:
    layers.${kind}.${name}
      or (throw "ame: no ${kind} layer named \"${name}\". Add it to layers.${kind}.");

  evalLayers =
    modules:
    (lib.evalModules {
      specialArgs = { inherit pkgs; };
      modules = [ ./layer.nix ] ++ modules;
    }).config;

  runTrailers = import ./run-trailers.nix { inherit pkgs; };
  mergeGuard = import ./merge-guard.nix { inherit pkgs; };

  mkStack =
    id:
    let
      upperModules =
        lib.optional (layers ? company) layers.company
        ++ map (pick "org") id.layers.orgs
        ++ map (pick "team") id.layers.teams;
      personalModules = lib.optional (layers ? personal.${id.login}) layers.personal.${id.login};

      merged = evalLayers (upperModules ++ personalModules);
      files =
        renderClaudeCode {
          upper = evalLayers upperModules;
          personal = evalLayers personalModules;
          sessionStartHook = lib.getExe runTrailers.sessionStart;
          mergeGuardHook = lib.getExe mergeGuard;
        }
        ++ [
          {
            path = "etc/gitconfig";
            text = lib.generators.toGitINI (
              lib.recursiveUpdate merged.git {
                user = {
                  inherit (id.git) name email;
                };
                # A config hook runs alongside each repository's own hooks.
                hook.ame-run-trailers = {
                  event = "prepare-commit-msg";
                  command = lib.getExe runTrailers.prepareCommitMsg;
                };
              }
            );
          }
          {
            path = "etc/ssh/authorized_keys";
            text = lib.concatMapStrings (k: k + "\n") id.sshKeys;
          }
          {
            path = "etc/ssh/ssh_config";
            text = id.sshConfig;
          }
          {
            path = "etc/nix/nix.conf";
            text = ''
              experimental-features = nix-command flakes
            ''
            + lib.optionalString (id.nixBuilders != [ ]) ''
              builders = ${lib.concatStringsSep " ; " id.nixBuilders}
              builders-use-substitutes = true
              # Builds run on the builders only, never in the pod.
              max-jobs = 0
            '';
          }
          {
            path = "etc/ssh/ssh_known_hosts";
            text = lib.concatMapStrings (k: k + "\n") id.sshKnownHosts;
          }
        ];
      env = pkgs.buildEnv {
        name = "ame-env-${id.login}";
        paths = merged.packages;
      };
      install =
        f:
        let
          src = f.source or (pkgs.writeText (baseNameOf f.path) f.text);
        in
        ''
          mkdir -p "$out/$(dirname ${lib.escapeShellArg f.path})"
          cp -rL ${src} "$out/"${lib.escapeShellArg f.path}
        '';
    in
    pkgs.runCommand "ame-stack-${id.login}" { } ''
      mkdir -p $out
      ln -s ${env} $out/env
      ${lib.concatMapStrings install files}
    '';

  stacks = lib.mapAttrs (_: mkStack) ids;

  image = import ./box-image.nix { inherit pkgs stacks; };
  # The tag is a hash of the image's inputs, so a new stack rolls the StatefulSets.
  imageRef = "${image.imageName}:${image.imageTag}";

  boxManifests =
    id:
    let
      ns = "u-${id.login}";
      name = "box-${id.login}";
      labels = {
        "app.kubernetes.io/name" = "ame-box";
        "app.kubernetes.io/instance" = name;
      };
      stack = stacks.${id.login};
      meta = {
        inherit name labels;
        namespace = ns;
      };
    in
    [
      {
        apiVersion = "v1";
        kind = "Namespace";
        metadata = {
          name = ns;
          # Baseline, not restricted: the box runs sshd and setpriv as root to log in and drop to the user's uid.
          # Baseline still refuses privileged pods, host namespaces and hostPath volumes, so namespace admins
          # can't reach the node. Audit records what restricted would refuse.
          labels = labels // {
            "pod-security.kubernetes.io/enforce" = "baseline";
            "pod-security.kubernetes.io/audit" = "restricted";
          };
        };
      }
      {
        apiVersion = "v1";
        kind = "Service";
        metadata = meta;
        spec = {
          selector = labels;
          ports = [
            {
              name = "ssh";
              port = 22;
              targetPort = "ssh";
            }
          ];
        };
      }
      {
        apiVersion = "apps/v1";
        kind = "StatefulSet";
        metadata = meta;
        spec = {
          serviceName = name;
          replicas = 1;
          selector.matchLabels = labels;
          template = {
            metadata.labels = labels;
            spec.volumes = [
              {
                # Keys and kubeconfigs that the deploy applies for this box. Optional, so a box without any starts.
                # World-readable is fine: only the box container mounts it, and ssh accepts keys that root owns.
                name = "credentials";
                secret = {
                  secretName = "box-credentials";
                  optional = true;
                  defaultMode = 292; # 0444
                };
              }
            ]
            ++ lib.optional profileConfig.tailscale {
              name = "tailscale-auth";
              # Optional, so the box starts before the key exists. The sidecar waits for it.
              secret = {
                secretName = "tailscale-auth";
                optional = true;
              };
            };
            spec.initContainers = [
              {
                name = "nix-seed";
                image = imageRef;
                imagePullPolicy = "IfNotPresent";
                command = [ "/bin/ame-nix-seed" ];
                volumeMounts = [
                  {
                    name = "nix";
                    mountPath = "/mnt/nix";
                  }
                ];
              }
            ];
            spec.containers = [
              {
                name = "box";
                image = imageRef;
                # No registry: the deploy step loads the image into the node.
                imagePullPolicy = "IfNotPresent";
                env = lib.mapAttrsToList lib.nameValuePair {
                  AME_LOGIN = id.login;
                  AME_PROFILE = profile;
                  AME_STACK = "${stack}";
                  # The store hash identifies the exact stack, for the AME-Stack commit trailer.
                  AME_STACK_HASH = builtins.substring 0 32 (baseNameOf "${stack}");
                  AME_CREDENTIAL_MODE = id.credentialMode;
                  AME_REMOTE_CONTROL = lib.boolToString profileConfig.remoteControl;
                  # The image is read-only, so Claude Code upgrades by rebuild.
                  DISABLE_AUTOUPDATER = "1";
                  HOME = "/home/${id.login}";
                };
                ports = [
                  {
                    name = "ssh";
                    containerPort = 22;
                  }
                ];
                volumeMounts = [
                  {
                    name = "home";
                    mountPath = "/home/${id.login}";
                  }
                  {
                    name = "nix";
                    mountPath = "/nix";
                  }
                  {
                    name = "credentials";
                    mountPath = "/run/ame/credentials";
                    readOnly = true;
                  }
                ];
              }
            ]
            # Joins the tailnet as box-<login> and forwards to the box's sshd over the pod's loopback.
            ++ lib.optional profileConfig.tailscale {
              name = "tailscale";
              image = imageRef;
              imagePullPolicy = "IfNotPresent";
              command = [ "/bin/ame-tailscale" ];
              env = lib.mapAttrsToList lib.nameValuePair (
                {
                  AME_LOGIN = id.login;
                  AME_TAILSCALE_AUTH_KEY_FILE = "/run/secrets/tailscale/authkey";
                  AME_TAILSCALE_STATE_DIR = "/var/lib/tailscale";
                }
                // lib.optionalAttrs (tailscaleLoginServer != null) {
                  AME_TAILSCALE_LOGIN_SERVER = tailscaleLoginServer;
                }
              );
              volumeMounts = [
                {
                  name = "tailscale-auth";
                  mountPath = "/run/secrets/tailscale";
                  readOnly = true;
                }
                {
                  name = "tailscale-state";
                  mountPath = "/var/lib/tailscale";
                }
              ];
            };
          };
          volumeClaimTemplates = [
            {
              # The API server fills in apiVersion, kind, volumeMode and status. kubectl apply replaces
              # this list whole, so without them every apply reports the box as configured.
              apiVersion = "v1";
              kind = "PersistentVolumeClaim";
              metadata.name = "home";
              spec = {
                storageClassName = "local-path";
                accessModes = [ "ReadWriteOnce" ];
                resources.requests.storage = homeSize;
                volumeMode = "Filesystem";
              };
              status.phase = "Pending";
            }
            {
              apiVersion = "v1";
              kind = "PersistentVolumeClaim";
              metadata.name = "nix";
              spec = {
                storageClassName = "local-path";
                accessModes = [ "ReadWriteOnce" ];
                resources.requests.storage = nixSize;
                volumeMode = "Filesystem";
              };
              status.phase = "Pending";
            }
          ]
          # The sidecar's node key. Apart from home, so the box can't read it.
          ++ lib.optional profileConfig.tailscale {
            apiVersion = "v1";
            kind = "PersistentVolumeClaim";
            metadata.name = "tailscale-state";
            spec = {
              storageClassName = "local-path";
              accessModes = [ "ReadWriteOnce" ];
              resources.requests.storage = "64Mi";
              volumeMode = "Filesystem";
            };
            status.phase = "Pending";
          };
        };
      }
    ]
    ++ [
      {
        # Selects every pod in the namespace. No ingress rules: the sidecar reaches sshd over loopback.
        # Egress: DNS and the public internet, so neither the box nor anything else in the namespace
        # reaches the other boxes, the node, the API server or the LAN.
        apiVersion = "networking.k8s.io/v1";
        kind = "NetworkPolicy";
        metadata = meta // {
          name = "${name}-isolate";
        };
        spec = {
          podSelector = { };
          policyTypes = [
            "Ingress"
            "Egress"
          ];
          egress = [
            {
              to = [
                {
                  namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "kube-system";
                  podSelector.matchLabels.k8s-app = "kube-dns";
                }
              ];
              ports = [
                {
                  port = 53;
                  protocol = "UDP";
                }
                {
                  port = 53;
                  protocol = "TCP";
                }
              ];
            }
            {
              to = [
                {
                  ipBlock = {
                    cidr = "0.0.0.0/0";
                    # Private, tailnet (CGNAT) and link-local ranges. The pod and service networks are private too.
                    except = [
                      "10.0.0.0/8"
                      "172.16.0.0/12"
                      "192.168.0.0/16"
                      "100.64.0.0/10"
                      "169.254.0.0/16"
                    ];
                  };
                }
              ];
            }
          ]
          ++ id.egress;
        };
      }
    ]
    ++ lib.optional profileConfig.oidc {
      apiVersion = "rbac.authorization.k8s.io/v1";
      kind = "RoleBinding";
      metadata = meta // {
        name = "${name}-owner";
      };
      roleRef = {
        apiGroup = "rbac.authorization.k8s.io";
        kind = "ClusterRole";
        name = boxOwnerRole.metadata.name;
      };
      subjects = [
        {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "User";
          name = "${oidcUsernamePrefix}${id.oidcUser}";
        }
      ];
    };

  # What an identity may do in its own box namespace: look around, exec and attach to work in the box,
  # read logs, port-forward and restart the pod. It can't write NetworkPolicies, RBAC, ServiceAccounts
  # or Secrets, so it can't re-open the box's egress, and it can't read Secrets, so a stolen kubeconfig
  # gets no keys. Changes to the box go through the deploy.
  boxOwnerRole = {
    apiVersion = "rbac.authorization.k8s.io/v1";
    kind = "ClusterRole";
    metadata.name = "ame-box-owner";
    rules = [
      {
        apiGroups = [ "" ];
        resources = [
          "pods"
          "pods/log"
          "services"
          "endpoints"
          "configmaps"
          "persistentvolumeclaims"
          "events"
        ];
        verbs = [
          "get"
          "list"
          "watch"
        ];
      }
      {
        apiGroups = [ "" ];
        resources = [ "pods" ];
        verbs = [ "delete" ];
      }
      {
        # kubectl opens exec and attach over WebSockets, which the API server authorizes as get.
        apiGroups = [ "" ];
        resources = [
          "pods/exec"
          "pods/attach"
          "pods/portforward"
        ];
        verbs = [
          "get"
          "create"
        ];
      }
      {
        apiGroups = [ "apps" ];
        resources = [ "statefulsets" ];
        verbs = [
          "get"
          "list"
          "watch"
        ];
      }
      {
        apiGroups = [ "networking.k8s.io" ];
        resources = [ "networkpolicies" ];
        verbs = [
          "get"
          "list"
          "watch"
        ];
      }
    ];
  };

  manifests =
    lib.optional profileConfig.oidc boxOwnerRole ++ lib.concatMap boxManifests (lib.attrValues ids);
in
{
  inherit
    stacks
    manifests
    image
    imageRef
    ;
  profile = profileConfig // {
    name = profile;
  };
  identities = ids;
  # One file that `kubectl apply -f` takes. JSON is valid YAML, so no converter is needed.
  bundle = pkgs.writeText "ame-bundle-${profile}.json" (
    builtins.toJSON {
      apiVersion = "v1";
      kind = "List";
      items = manifests;
    }
  );
}
