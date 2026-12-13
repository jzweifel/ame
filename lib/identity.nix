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

    credentialMode = mkOption {
      type = types.enum [ "subscription" ];
      default = "subscription";
      description = "How the box signs in to the model provider. Only subscription mode (the user signs in inside the box) exists so far.";
    };
  };
}
