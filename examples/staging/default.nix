# Fake identities for the staging host, ame-stg. `nix run .#deploy-staging` deploys them with
# the staging profile, so an agent can try a change to AME on a cluster that holds nothing real.
# They reuse the fake layers in examples/stack. No GitHub App and no real logins.
{
  identities = {
    stg-a = {
      git = {
        name = "Staging A";
        email = "stg-a@example.com";
      };
      layers.teams = [ "ame" ];
    };
    stg-b = {
      git = {
        name = "Staging B";
        email = "stg-b@example.com";
      };
    };
  };

  layers = {
    company = ../stack/layers/company.nix;
    team.ame = ../stack/layers/team/ame.nix;
  };
}
