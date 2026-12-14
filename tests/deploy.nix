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
      # headscale on the test node. Pods reach the node on its own address.
      tailscaleLoginServer = "http://192.168.1.1:8080";
      # The node's private address is outside the boxes' default egress.
      extraBoxEgress = [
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
      # A tailnet control server for the boxes' Tailscale sidecars.
      services.headscale = {
        enable = true;
        address = "0.0.0.0";
        port = 8080;
        settings = {
          server_url = "http://192.168.1.1:8080";
          dns = {
            base_domain = "tailnet.test";
            magic_dns = false;
            override_local_dns = false;
          };
          # No internet in the test, so no DERP map to fetch. headscale needs one region, and login never uses it.
          derp = {
            urls = [ ];
            paths = [
              # YAML, not JSON: the region id is an integer map key.
              (pkgs.writeText "derp.yaml" ''
                regions:
                  900:
                    regionid: 900
                    regioncode: test
                    regionname: Unused
                    nodes:
                      - name: 900a
                        regionid: 900
                        hostname: derp.invalid
              '')
            ];
          };
        };
      };
      networking.firewall.allowedTCPPorts = [ 8080 ];
      environment.systemPackages = [
        deploy
        pkgs.jq
      ];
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

    with subtest("Pod Security refuses a privileged hostPath pod in a box namespace"):
        pod = '{"apiVersion":"v1","kind":"Pod","metadata":{"name":"escape"},"spec":{"containers":[{"name":"c","image":"x","securityContext":{"privileged":true},"volumeMounts":[{"name":"root","mountPath":"/host"}]}],"volumes":[{"name":"root","hostPath":{"path":"/"}}]}}'
        out = machine.fail(f"echo '{pod}' | k3s kubectl -n u-user-a create --dry-run=server -f - 2>&1")
        assert "violates PodSecurity" in out, out

    with subtest("the Tailscale sidecar waits for a key, then joins as box-<login>"):
        pod = "-n u-user-a box-user-a-0"
        machine.wait_until_succeeds(f"k3s kubectl logs {pod} -c tailscale | grep -q 'waiting for a Tailscale auth key'", timeout=60)
        machine.wait_for_unit("headscale.service")
        machine.succeed("headscale users create boxes")
        user_id = machine.succeed("headscale users list -o json | jq -r '.[] | select(.name == \"boxes\") | .id'").strip()
        key = machine.succeed(f"headscale preauthkeys create --user {user_id} --expiration 1h -o json | jq -r .key").strip()
        machine.succeed(f"k3s kubectl -n u-user-a create secret generic tailscale-auth --from-literal=authkey={key}")
        # The kubelet refreshes a secret volume within about a minute, and the sidecar checks every 30 seconds.
        machine.wait_until_succeeds("headscale nodes list -o json | jq -e 'any(.[]; .given_name == \"box-user-a\")'", timeout=240)
        # The box container sees neither the key nor the node key.
        machine.fail(f"k3s kubectl exec {pod} -c box -- test -e /run/secrets/tailscale")
        machine.fail(f"k3s kubectl exec {pod} -c box -- test -e /var/lib/tailscale")

    with subtest("NetworkPolicy keeps a box away from the other box and the node"):
        pod = "-n u-user-a box-user-a-0"
        other = machine.succeed("k3s kubectl -n u-user-b get pod box-user-b-0 -o jsonpath='{.status.podIP}'").strip()
        connect = lambda host, port: f"k3s kubectl exec {pod} -c box -- timeout 5 bash -c 'exec 3<>/dev/tcp/{host}/{port}'"
        # The allowed rule works, so a refusal below comes from the policy.
        machine.succeed(connect("192.168.1.1", 8080))
        machine.fail(connect(other, 22))
        machine.fail(connect("192.168.1.1", 6443))
        machine.fail(connect("10.43.0.1", 443))

    with subtest("a second deploy skips the import and changes nothing"):
        out = machine.succeed("ame-deploy 2>&1")
        assert "already has" in out, out
        assert "configured" not in out, out
  '';
}
