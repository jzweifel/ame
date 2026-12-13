{
  description = "AME: Agent Management Environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
    in
    {
      lib.mkAme = import ./lib/mk-ame.nix { inherit (nixpkgs) lib; };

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

      checks = forAllSystems (
        system:
        import ./tests/mk-ame.nix {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (self.lib) mkAme;
        }
      );
    };
}
