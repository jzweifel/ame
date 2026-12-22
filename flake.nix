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
      # The KM tools. A KM repo records the ame commit that its template came from.
      kmFor =
        system:
        import ./lib/km.nix {
          pkgs = pkgsFor system;
          rev = self.shortRev or self.dirtyShortRev or null;
        };
      handoffFor =
        system:
        import ./lib/handoff.nix {
          pkgs = pkgsFor system;
          inherit (kmFor system) ameKm;
        };
      metricsFor =
        system:
        import ./lib/metrics.nix {
          pkgs = pkgsFor system;
          handoff = handoffFor system;
        };
      allSystems = [
        "aarch64-darwin"
        "x86_64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
    in
    {
      lib = {
        mkAme = import ./lib/mk-ame.nix {
          inherit (nixpkgs) lib;
          rev = self.rev or self.dirtyRev or null;
        };
        # The deploy command for a mkAme result. A consumer exposes it as its apps.deploy.
        mkDeploy = import ./lib/deploy.nix;
        # The smoke test for a mkAme result and its deploy command.
        mkSmoke = import ./lib/smoke.nix;
      };

      packages = nixpkgs.lib.genAttrs allSystems (
        system:
        {
          ame-km = (kmFor system).ameKm;
          km-init = (kmFor system).kmInit;
          ame-metrics = metricsFor system;
        }
        # Every check except the VM tests, which take 20 minutes or more and which CI runs on
        # each pull request. Add a new VM test to this list and to the matrix in vm-tests.yml.
        // nixpkgs.lib.optionalAttrs (self.checks ? ${system}) {
          fast-checks = (pkgsFor system).linkFarm "ame-fast-checks" (
            removeAttrs self.checks.${system} [
              "box"
              "deploy"
            ]
            // {
              # Evaluates the example host, as `nix flake check` does, without building it.
              example-host = (pkgsFor system).writeText "example-host-drv" (
                builtins.unsafeDiscardStringContext self.nixosConfigurations.example-host.config.system.build.toplevel.drvPath
              );
            }
          );
        }
      );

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

      # `nix run .#deploy` deploys examples/demo to Rancher Desktop. The image is built for
      # the Linux of this machine's CPU, which is what Rancher Desktop's VM runs.
      apps = nixpkgs.lib.genAttrs allSystems (
        system:
        let
          cpu = nixpkgs.lib.head (nixpkgs.lib.splitString "-" system);
          deploy = self.lib.mkDeploy {
            pkgs = pkgsFor system;
            ame = self.lib.mkAme (
              import ./examples/demo
              // {
                pkgs = pkgsFor "${cpu}-linux";
                profile = "demo";
              }
            );
            defaultFlags = [
              "--load"
              "nerdctl"
              "--context"
              "rancher-desktop"
            ];
          };
          # ame-stg is an x86_64-linux VM. The `ame-stg` ssh host and kubectl context come from the box's credentials.
          staging = self.lib.mkAme (
            import ./examples/staging
            // {
              pkgs = pkgsFor "x86_64-linux";
              profile = "staging";
            }
          );
          deployStaging = self.lib.mkDeploy {
            pkgs = pkgsFor system;
            ame = staging;
            defaultFlags = [
              "--load"
              "k3s"
              "--ssh"
              "ame-stg"
              "--context"
              "ame-stg"
            ];
          };
        in
        {
          deploy = {
            type = "app";
            program = nixpkgs.lib.getExe deploy;
            meta.description = "Deploy the examples/demo boxes to Rancher Desktop";
          };
          deploy-staging = {
            type = "app";
            program = nixpkgs.lib.getExe deployStaging;
            meta.description = "Deploy the examples/staging boxes to the staging host, ame-stg";
          };
          smoke = {
            type = "app";
            program = nixpkgs.lib.getExe (
              self.lib.mkSmoke {
                pkgs = pkgsFor system;
                ame = staging;
                deploy = deployStaging;
                defaultIdentity = "stg-a";
              }
            );
            meta.description = "Deploy to the staging host and check that one staging box runs what this flake renders";
          };
          km-init = {
            type = "app";
            program = nixpkgs.lib.getExe (kmFor system).kmInit;
            meta.description = "Seed a new KM repo from the template: km-init <dir> [--remote <url>]";
          };
          metrics = {
            type = "app";
            program = nixpkgs.lib.getExe (metricsFor system);
            meta.description = "Print the exit measurement for merged PRs and handoffs: metrics --since 14d [--after <time|rev>]";
          };
        }
      );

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
          smoke = import ./tests/smoke.nix (args // { inherit (self.lib) mkDeploy mkSmoke; });
          trailer-lint = import ./tests/trailer-lint.nix { inherit pkgs; };
          run-trailers = import ./tests/run-trailers.nix {
            inherit pkgs;
            runTrailers = import ./lib/run-trailers.nix { inherit pkgs; };
          };
          add-guard = import ./tests/add-guard.nix {
            inherit pkgs;
            addGuard = import ./lib/add-guard.nix { inherit pkgs; };
          };
          charter = import ./tests/charter.nix {
            inherit pkgs;
            km = kmFor system;
          };
          km = import ./tests/km.nix {
            inherit pkgs;
            # Without a rev, as in the box image, so km-init takes the commit from AME_REV.
            km = import ./lib/km.nix { pkgs = pkgsFor system; };
          };
          handoff = import ./tests/handoff.nix {
            inherit pkgs;
            km = kmFor system;
            handoff = handoffFor system;
          };
          metrics = import ./tests/metrics.nix {
            inherit pkgs;
            metrics = metricsFor system;
          };
          friction = import ./tests/friction.nix {
            inherit pkgs;
            friction = import ./lib/friction.nix { inherit pkgs; };
          };
          run-capture = import ./tests/run-capture.nix {
            inherit pkgs;
            km = kmFor system;
            runCapture = import ./lib/run-capture.nix {
              inherit pkgs;
              inherit (kmFor system) ameKm;
            };
          };
        }
      );
    };
}
