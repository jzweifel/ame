{
  description = "AME: Agent Management Environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    {
      nixosModules = {
        ame-host = ./modules/ame-host.nix;
        default = self.nixosModules.ame-host;
      };

      # A minimal host that imports ame-host, so `nix flake check` evaluates the module.
      nixosConfigurations.example-host = nixpkgs.lib.nixosSystem {
        modules = [
          self.nixosModules.ame-host
          ./examples/host.nix
        ];
      };
    };
}
