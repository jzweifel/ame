# Fake identities and layers that exercise lib.mkAme. The flake's checks build
# this stack and test the result. Real data lives in the consumer repo.
{
  identities = {
    user-a = {
      git = {
        name = "User A";
        email = "user-a@example.com";
      };
      sshKeys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleKeyForTestsOnly user-a" ];
      layers.teams = [ "ame" ];
      # A build machine on the LAN that only user-a's box reaches.
      egress = [
        {
          to = [ { ipBlock.cidr = "192.168.1.1/32"; } ];
          ports = [
            {
              port = 8080;
              protocol = "TCP";
            }
          ];
        }
      ];
      sshConfig = ''
        Host builder
          HostName 192.168.1.1
          IdentityFile /run/ame/credentials/builder-key
      '';
      github = {
        installationId = 1;
        repositories = [
          "ame"
          "km"
        ];
      };
      km.repo = "https://github.com/user-a/km.git";
      nixBuilders = [
        "ssh-ng://nix-remote@builder x86_64-linux /run/ame/credentials/builder-key 4 1 kvm -"
      ];
      sshKnownHosts = [ "192.168.1.1 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExampleHostKeyForTestsOnly" ];
    };
    user-b = {
      # The OIDC provider knows user-b by another name.
      oidcUser = "bee";
      git = {
        name = "User B";
        email = "user-b@example.com";
      };
    };
  };

  layers = {
    company = ./layers/company.nix;
    team.ame = ./layers/team/ame.nix;
    personal.user-a = ./layers/personal/user-a.nix;
  };
}
