# The identity schema. One submodule per GitHub login.
{
  config,
  lib,
  name,
  ...
}:
let
  inherit (lib) mkOption types;
in
{
  options = {
    login = mkOption {
      # The login names Kubernetes objects, so it must be a DNS label.
      type = types.strMatching "[a-z0-9]([-a-z0-9]*[a-z0-9])?";
      default = name;
      description = "GitHub login, in lower case. Names the namespace `u-<login>` and the service `box-<login>`.";
    };

    oidcUser = mkOption {
      type = types.str;
      default = config.login;
      defaultText = lib.literalExpression "login";
      description = "User name in the OIDC provider's username claim, when it differs from the GitHub login. Its RoleBinding names `<oidcUsernamePrefix><oidcUser>`.";
    };

    git = {
      name = mkOption {
        type = types.str;
        description = "Commit author name.";
      };
      email = mkOption {
        type = types.str;
        description = "Commit author email.";
      };
    };

    sshKeys = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Public keys allowed to log in to the box, for example from `github.com/<login>.keys`.";
    };

    layers = {
      orgs = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Names of the org layers that apply.";
      };
      teams = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Names of the team layers that apply.";
      };
    };

    egress = mkOption {
      type = types.listOf (types.attrsOf types.anything);
      default = [ ];
      example = [
        {
          to = [ { ipBlock.cidr = "10.0.0.5/32"; } ];
          ports = [
            {
              port = 22;
              protocol = "TCP";
            }
          ];
        }
      ];
      description = ''
        NetworkPolicy egress rules for this identity's box only, for hosts on a private network such as a build machine.
        Give every field the API server defaults, such as protocol, or each apply reports the box as configured.
      '';
    };

    sshConfig = mkOption {
      type = types.lines;
      default = "";
      description = ''
        The box's system ssh_config, for example a Host block for a build machine.
        Private keys come from the box-credentials Secret, mounted at /run/ame/credentials.
      '';
    };

    sshKnownHosts = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Lines of the box's system ssh_known_hosts, so the first connection to a host needs no prompt.";
    };

    nixBuilders = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "ssh-ng://nix-remote@10.0.0.5 x86_64-linux /run/ame/credentials/builder-key 4 1 nixos-test,big-parallel,kvm - <base64 host key>"
      ];
      description = ''
        Nix remote builders for the box, in the nix.conf `builders` machine format, with keys from /run/ame/credentials.
        With builders set, the box builds nothing itself. Open the builders' SSH ports with `egress`.
      '';
    };

    github = {
      installationId = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = "The GitHub App's installation on this identity's account. null gives the box no GitHub token.";
      };
      repositories = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "ame" ];
        description = "Repos, by name in the installation's account, that the box's token may write to.";
      };
    };

    km = {
      mode = mkOption {
        type = types.enum [
          "off"
          "local"
          "git"
        ];
        default = if config.km.repo != null then "git" else "local";
        defaultText = lib.literalExpression ''if km.repo != null then "git" else "local"'';
        description = ''
          How the box keeps knowledge in ~/km.
          `git` clones `km.repo` and pushes to it. `local` makes ~/km from the template and never pushes.
          `off` gives the box no ~/km, and `ame-km` writes nothing.
          A box never changes an ~/km that already exists, whatever the mode.
        '';
      };
      repo = mkOption {
        type = types.nullOr types.str;
        default = config.kmRepo;
        defaultText = lib.literalExpression "kmRepo";
        example = "https://github.com/user-a/km.git";
        description = "The knowledge repo that a `git` mode box clones to ~/km with its GitHub token. Add it to `github.repositories`. Only `git` mode takes one.";
      };
    };

    kmRepo = mkOption {
      type = types.nullOr types.str;
      default = null;
      visible = false;
      description = "Deprecated: use `km.repo`. Kept for one release, with a warning.";
    };

    credentialMode = mkOption {
      type = types.enum [ "subscription" ];
      default = "subscription";
      description = "How the box signs in to the model provider. Only subscription mode (the user signs in inside the box) exists so far.";
    };
  };
}
