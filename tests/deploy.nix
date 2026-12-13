# Deploys the fake stack to a single-node k3s with the deploy command, as it would
# run on the node, and checks that both boxes come up. Needs a Linux builder with KVM.
{
  pkgs,
  mkAme,
  mkDeploy,
}:
let
  example = import ../examples/stack;
  ame = mkAme (
    example
    // {
      inherit pkgs;
      profile = "staging";
    }
  );
  deploy = mkDeploy {
    inherit pkgs ame;
    defaultFlags = [
      "--load"
      "k3s"
    ];
  };
in
pkgs.testers.runNixOSTest {
  name = "ame-deploy";
  nodes.machine =
    { config, ... }:
    {
      virtualisation = {
        diskSize = 8192;
        memorySize = 4096;
        cores = 2;
      };
      services.k3s = {
        enable = true;
        role = "server";
        # The test has no network, so k3s starts from its bundled images.
        images = [ config.services.k3s.package.airgap-images ];
        extraFlags = [
          "--disable=coredns,metrics-server,servicelb,traefik"
        ];
      };
      environment.systemPackages = [ deploy ];
    };
  testScript = ''
    machine.wait_for_unit("k3s.service")
    machine.wait_until_succeeds("k3s kubectl get node machine | grep -w Ready", timeout=180)

    with subtest("deploy imports the image and both boxes roll out"):
        machine.succeed("ame-deploy --dry-run")
        machine.succeed("ame-deploy --timeout 10m")
        machine.succeed("k3s ctr images ls -q | grep -xF docker.io/library/${ame.imageRef}")

    with subtest("each box runs its own stack"):
        for login in ["user-a", "user-b"]:
            pod = f"-n u-{login} box-{login}-0"
            machine.succeed(f"k3s kubectl wait --for=condition=Ready pod {pod} --timeout=60s")
            assert machine.succeed(f"k3s kubectl exec {pod} -- printenv AME_LOGIN").strip() == login
            machine.succeed(f"k3s kubectl exec {pod} -- test -f /etc/claude-code/managed-settings.json")
            machine.succeed(f"k3s kubectl exec {pod} -- claude --version")

    with subtest("a second deploy skips the import and changes nothing"):
        out = machine.succeed("ame-deploy 2>&1")
        assert "already has" in out, out
        assert "configured" not in out, out
  '';
}
