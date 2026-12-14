# Fake identities and layers for a laptop demo on Rancher Desktop. `nix run .#deploy`
# in this repo deploys them with the demo profile: no tailnet, no OIDC.
{
  identities = {
    user-a = {
      git = {
        name = "User A";
        email = "user-a@example.com";
      };
      layers.teams = [ "platform" ];
    };
    user-b = {
      git = {
        name = "User B";
        email = "user-b@example.com";
      };
    };
  };

  layers = {
    company = ./layers/company.nix;
    team.platform = ./layers/platform.nix;
  };
}
