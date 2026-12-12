# The AME host: a single-node k3s server with Tailscale, a post-quantum-only sshd
# and optional OIDC login for kubectl. Consumers (for example the homelab repo)
# import this module and supply the host's hardware, secrets and identities.
{ config, lib, ... }:
let
  cfg = config.ame.host;
  oidc = cfg.oidc;
  apiserverArg = name: value: "--kube-apiserver-arg=${name}=${value}";
in
{
  options.ame.host = {
    enable = lib.mkEnableOption "the AME host (single-node k3s server)";

    k3sTokenFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = "File with the k3s cluster token, for example a sops-nix secret path. Keeps the token out of the Nix store.";
    };

    oidc = {
      enable = lib.mkEnableOption "OIDC login to the k3s API server";

      issuerUrl = lib.mkOption {
        type = lib.types.str;
        example = "https://id.example.com";
        description = "Issuer URL of the OIDC provider.";
      };

      clientId = lib.mkOption {
        type = lib.types.str;
        description = "OIDC client id that the API server accepts tokens for.";
      };

      usernameClaim = lib.mkOption {
        type = lib.types.str;
        default = "preferred_username";
        description = "Token claim that holds the Kubernetes user name. AME expects it to be the identity's GitHub login.";
      };

      usernamePrefix = lib.mkOption {
        type = lib.types.str;
        default = "oidc:";
        description = "Prefix added to OIDC user names, so RoleBindings name subjects as `oidc:<login>`.";
      };

      groupsClaim = lib.mkOption {
        type = lib.types.str;
        default = "groups";
        description = "Token claim that holds the user's groups.";
      };

      groupsPrefix = lib.mkOption {
        type = lib.types.str;
        default = "oidc:";
        description = "Prefix added to OIDC group names.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        # Older Tailscale silently falls back to classical key exchange (ADR-0013).
        assertion = lib.versionAtLeast config.services.tailscale.package.version "1.106";
        message = "ame.host needs Tailscale 1.106 or later for post-quantum key exchange.";
      }
    ];

    services.k3s = {
      enable = true;
      role = "server";
      tokenFile = cfg.k3sTokenFile;
      extraFlags = [
        "--secrets-encryption"
      ]
      ++ lib.optionals oidc.enable [
        (apiserverArg "oidc-issuer-url" oidc.issuerUrl)
        (apiserverArg "oidc-client-id" oidc.clientId)
        (apiserverArg "oidc-username-claim" oidc.usernameClaim)
        (apiserverArg "oidc-username-prefix" oidc.usernamePrefix)
        (apiserverArg "oidc-groups-claim" oidc.groupsClaim)
        (apiserverArg "oidc-groups-prefix" oidc.groupsPrefix)
      ];
    };

    # Pods reach the API server through the host, so the NixOS firewall must allow it.
    networking.firewall.allowedTCPPorts = [ 6443 ];

    services.tailscale.enable = true;

    services.openssh = {
      enable = true;
      settings = {
        # ML-KEM only: clients without post-quantum key exchange fail closed (ADR-0013).
        KexAlgorithms = [ "mlkem768x25519-sha256" ];
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };
  };
}
