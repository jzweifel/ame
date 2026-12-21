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
      layers.teams = [
        "ame"
        "skills"
      ];
    };
    stg-b = {
      git = {
        name = "Staging B";
        email = "stg-b@example.com";
      };
      # Only the skills, so they can be tried with KM off.
      layers.teams = [ "skills" ];
      # stg-a keeps a local ~/km. stg-b has none, to try AME without KM.
      km.mode = "off";
    };
  };

  layers = {
    company = ../stack/layers/company.nix;
    team.ame = ../stack/layers/team/ame.nix;
    team.skills = ./layers/team/skills.nix;
  };
}
