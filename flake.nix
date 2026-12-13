{
  description = "AME: Agent Management Environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      # The box image carries Claude Code, which has an unfree license.
      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
        };
    in
    {
      lib = {
        mkAme = import ./lib/mk-ame.nix { inherit (nixpkgs) lib; };
        # The deploy command for a mkAme result. A consumer exposes it as its apps.deploy.
        mkDeploy = import ./lib/deploy.nix;
      };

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

      # The box image is Linux only, so the checks need a Linux system or builder.
      checks = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (
        system:
        let
          pkgs = pkgsFor system;
          args = {
            inherit pkgs;
            inherit (self.lib) mkAme;
          };
        in
        import ./tests/mk-ame.nix args
        // {
          box = import ./tests/box.nix args;
          deploy = import ./tests/deploy.nix (args // { inherit (self.lib) mkDeploy; });
        }
      );
    };
}
