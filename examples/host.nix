# The smallest host that uses ame-host. It exists so `nix flake check` evaluates
# the module. Real hosts, such as ame0, live in the consumer repo.
{
  nixpkgs.hostPlatform = "x86_64-linux";
  system.stateVersion = "26.11";

  boot.loader.grub.device = "nodev";
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  ame.host = {
    enable = true;
    k3sTokenFile = "/run/secrets/k3s-token";
    oidc = {
      enable = true;
      issuerUrl = "https://id.example.com";
      clientId = "k3s";
    };
  };
}
