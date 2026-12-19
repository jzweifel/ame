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
      # homelab, for the tailnet sidecar and the owner role. Remote Control retries without a login.
      profile = "homelab";
      # headscale on the test node. Pods reach the node on its own address, which user-a's
      # example egress opens. user-b's sidecar needs it too.
      tailscaleLoginServer = "http://192.168.1.1:8080";
      # A fake GitHub API on the test node, for the token minter.
      githubApp = {
        appId = 7;
        apiUrl = "http://192.168.1.1:8081";
      };
      identities = example.identities // {
        user-b = example.identities.user-b // {
          inherit (example.identities.user-a) egress;
        };
      };
    }
  );
  # The App's key as a sops file, encrypted to an age key made for this test, so the deploy applies it to a fresh cluster.
  # data, not stringData: kubectl apply reports stringData as changed on every deploy.
  testSecrets =
    pkgs.runCommand "ame-test-secrets"
      {
        nativeBuildInputs = with pkgs; [
          age
          jq
          openssl
          sops
        ];
      }
      ''
        mkdir $out
        age-keygen -o $out/age.key 2> /dev/null
        openssl genrsa 2048 > key.pem
        jq -n --rawfile key key.pem '{apiVersion: "v1", kind: "Secret", metadata: {name: "github-app", namespace: "ame-system"}, data: {"private-key.pem": ($key | @base64)}}' > secrets.json
        sops --encrypt --age "$(age-keygen -y $out/age.key)" secrets.json > $out/secrets.json
      '';
  deploy = mkDeploy {
    inherit pkgs ame;
    secrets = [ "${testSecrets}/secrets.json" ];
    defaultFlags = [
      "--load"
      "k3s"
    ];
    tailscaleAuthKeyCommand = ''
      user=$(headscale users list -o json | jq -r '.[] | select(.name == "boxes") | .id')
      headscale preauthkeys create --user "$user" --expiration 1h -o json | jq -r .key
    '';
  };
  # Answers the App's token requests like GitHub, after it checks the JWT's issuer, and logs each request body.
  fakeGitHub = pkgs.writers.writePython3 "fake-github" { flakeIgnore = [ "E501" ]; } ''
    import base64
    import json
    import re
    from http.server import BaseHTTPRequestHandler, HTTPServer


    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            m = re.fullmatch(r"/app/installations/(\d+)/access_tokens", self.path)
            auth = self.headers.get("Authorization", "")
            parts = auth.removeprefix("Bearer ").split(".")
            ok = m and auth.startswith("Bearer ") and len(parts) == 3
            if ok:
                payload = parts[1] + "=" * (-len(parts[1]) % 4)
                ok = json.loads(base64.urlsafe_b64decode(payload))["iss"] == "7"
            if not ok:
                self.send_response(401)
                self.end_headers()
                return
            body = self.rfile.read(int(self.headers["Content-Length"]))
            with open("/tmp/github-requests", "ab") as f:
                f.write(body + b"\n")
            reply = json.dumps({"token": "ghs_fake_" + m.group(1)}).encode()
            self.send_response(201)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(reply)


    HTTPServer(("0.0.0.0", 8081), Handler).serve_forever()
  '';
in
pkgs.testers.runNixOSTest {
  name = "ame-deploy";
  nodes.machine =
    { config, ... }:
    {
      # The host module, as ame0 and ame-stg run it, without OIDC.
      imports = [ ../modules/ame-host.nix ];
      ame.host.enable = true;
      virtualisation = {
        diskSize = 16384;
        memorySize = 4096;
        cores = 2;
      };
      services.k3s = {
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
      environment.variables.SOPS_AGE_KEY_FILE = "${testSecrets}/age.key";
      networking.firewall.allowedTCPPorts = [
        8080
        8081
      ];
      systemd.services.fake-github = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig.ExecStart = fakeGitHub;
      };
      environment.systemPackages = [
        deploy
        pkgs.jq
        pkgs.openssl
      ];
    };
  testScript = ''
    machine.wait_for_unit("k3s.service")
    machine.wait_until_succeeds("k3s kubectl get node machine | grep -w Ready", timeout=180)

    machine.wait_for_unit("headscale.service")
    machine.succeed("headscale users create boxes")

    with subtest("deploy imports the image and both boxes roll out"):
        out = machine.succeed("ame-deploy --dry-run")
        assert "would make a Tailscale auth key for box-user-a" in out, out
        machine.succeed("ame-deploy --timeout 30m")
        machine.succeed("k3s ctr images ls -q | grep -xF docker.io/library/${ame.imageRef}")

    with subtest("each box runs its own stack"):
        for login in ["user-a", "user-b"]:
            pod = f"-n u-{login} box-{login}-0"
            machine.succeed(f"k3s kubectl wait --for=condition=Ready pod {pod} --timeout=60s")
            assert machine.succeed(f"k3s kubectl exec {pod} -- printenv AME_LOGIN").strip() == login
            machine.succeed(f"k3s kubectl exec {pod} -- test -f /etc/claude-code/managed-settings.json")
            machine.succeed(f"k3s kubectl exec {pod} -- claude --version")
            # The init container seeded the box's own /nix volume, owned by the box user.
            assert machine.succeed(f"k3s kubectl exec {pod} -c box -- stat -c %u /nix/store").strip() == "1000"
            machine.succeed(f"k3s kubectl exec {pod} -c box -- nix --version")

    with subtest("the minter writes user-a's App token, and the box reads it"):
        # The deploy applied the key from its sops file into ame-system, which only the bundle makes.
        machine.succeed("k3s kubectl -n ame-system get secret github-app")
        machine.wait_until_succeeds("k3s kubectl -n u-user-a get secret github-token", timeout=180)
        machine.succeed("jq -e 'select(.repositories == [\"ame\", \"km\"] and .permissions.contents == \"write\" and (.permissions | has(\"administration\") | not))' /tmp/github-requests")
        # A Secret volume catches up within about two minutes.
        pod = "-n u-user-a box-user-a-0"
        machine.wait_until_succeeds(f"k3s kubectl exec {pod} -c box -- cat /run/ame/github/token | grep -x ghs_fake_1", timeout=240)
        machine.fail("k3s kubectl -n u-user-b get secret github-token")
        machine.fail("k3s kubectl auth can-i --as oidc:user-a -n ame-system get pods")

    with subtest("the API server's audit log names who made each request, without bodies"):
        audit_log = "/var/lib/rancher/k3s/server/logs/audit.log"
        machine.succeed(f"jq -s -e 'any(.[]; .user.username == \"system:serviceaccount:ame-system:github-token-minter\" and .objectRef.resource == \"secrets\")' {audit_log}")
        machine.succeed(f"jq -s -e 'all(.[]; has(\"requestObject\") | not)' {audit_log}")

    with subtest("Pod Security refuses a privileged hostPath pod in a box namespace"):
        pod = '{"apiVersion":"v1","kind":"Pod","metadata":{"name":"escape"},"spec":{"containers":[{"name":"c","image":"x","securityContext":{"privileged":true},"volumeMounts":[{"name":"root","mountPath":"/host"}]}],"volumes":[{"name":"root","hostPath":{"path":"/"}}]}}'
        out = machine.fail(f"echo '{pod}' | k3s kubectl -n u-user-a create --dry-run=server -f - 2>&1")
        assert "violates PodSecurity" in out, out

    with subtest("deploy makes each box a Tailscale auth key, and each sidecar joins as box-<login>"):
        pod = "-n u-user-a box-user-a-0"
        # The kubelet refreshes a secret volume within about a minute, and the sidecar checks every 30 seconds.
        for login in ["user-a", "user-b"]:
            machine.wait_until_succeeds(f"headscale nodes list -o json | jq -e 'any(.[]; .given_name == \"box-{login}\")'", timeout=240)
        # The box container sees neither the key nor the node key.
        machine.fail(f"k3s kubectl exec {pod} -c box -- test -e /run/secrets/tailscale")
        machine.fail(f"k3s kubectl exec {pod} -c box -- test -e /var/lib/tailscale")

    with subtest("the owner role works in the box but can't read Secrets or undo the isolation"):
        can = lambda what: f"k3s kubectl auth can-i --as oidc:user-a -n u-user-a {what}"
        for what in ["create pods --subresource=exec", "get pods --subresource=exec", "create pods --subresource=attach", "get pods --subresource=log", "delete pods", "get networkpolicies"]:
            machine.succeed(can(what))
        for what in ["get secrets", "list secrets", "create networkpolicies", "delete networkpolicies", "create rolebindings", "create serviceaccounts", "create pods"]:
            machine.fail(can(what))
        machine.fail("k3s kubectl auth can-i --as oidc:user-a -n u-user-b create pods --subresource=exec")
        machine.succeed("k3s kubectl auth can-i --as oidc:bee -n u-user-b create pods --subresource=exec")

    with subtest("the owner's exec and attach reach the box container, not the Tailscale sidecar"):
        pod = "-n u-user-a box-user-a-0"
        machine.succeed(f"k3s kubectl --as oidc:user-a exec {pod} -c box -- sh -c :")
        machine.succeed(f"k3s kubectl --as oidc:user-a exec {pod} -- sh -c :")
        out = machine.fail(f"k3s kubectl --as oidc:user-a exec {pod} -c tailscale -- sh -c : 2>&1")
        assert "exec and attach reach only the box container" in out, out
        out = machine.fail(f"timeout 30 k3s kubectl --as oidc:user-a attach {pod} -c tailscale 2>&1")
        assert "exec and attach reach only the box container" in out, out
        # cluster-admin keeps full access.
        machine.succeed(f"k3s kubectl exec {pod} -c tailscale -- sh -c :")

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
        assert "Tailscale auth key" not in out, out
        assert "configured" not in out, out

    with subtest("--rev passes the ame commit to each box without a new image"):
        machine.fail("ame-deploy --rev not-a-sha --dry-run")
        out = machine.succeed("ame-deploy --rev 0123456789abcdef --timeout 30m 2>&1")
        assert "already has" in out, out
        for login in ["user-a", "user-b"]:
            pod = f"-n u-{login} box-{login}-0"
            machine.wait_until_succeeds(f"k3s kubectl exec {pod} -c box -- printenv AME_REV | grep -x 0123456789abcdef", timeout=300)
  '';
}
