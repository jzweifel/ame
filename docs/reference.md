# AME reference

The flake outputs, the `lib.mkAme` and `lib.mkDeploy` interfaces, and what a box does when it starts. For a tour, start with the [README](../README.md) and the [guides](guides/).

## Flake outputs

| Output | What it is |
|---|---|
| `nixosModules.ame-host` | The AME host: a single-node k3s server with secrets encryption and an API audit log, Tailscale 1.106 or later, an sshd that offers only ML-KEM key exchange, and optional OIDC login for kubectl |
| `nixosConfigurations.example-host` | A minimal host that uses `ame-host`, so `nix flake check` evaluates the module |
| `lib.mkAme` | The layer engine: merges each identity's layers, renders them for Claude Code, and builds the Kubernetes manifest bundle |
| `checks.<system>.mk-ame` | Builds `lib.mkAme` on the fake stack in `examples/stack` and tests the result |
| `lib.mkDeploy` | The deploy command for a `lib.mkAme` result: loads the box image, applies Secrets from sops files and the bundle, and waits for the boxes |
| `checks.<system>.box` | A NixOS VM test that runs a box from the fake stack in Docker and checks it over SSH |
| `checks.<system>.deploy` | A NixOS VM test that deploys the fake stack to a single-node k3s and checks that both boxes come up |
| `packages.<system>.fast-checks` | Builds every check except the VM tests, `box` and `deploy`, and evaluates `example-host`. Linux only, like the checks |
| `checks.<system>.trailer-lint` | Runs `ci/trailer-lint.sh` on saved pull request data, with a fake `gh`, and runs shellcheck on it |
| `checks.<system>.run-trailers` | Runs the commit hook on scratch commits and transcripts: the run, stack and model trailers |
| `apps.<system>.deploy` | Deploys the fake identities in `examples/demo` to Rancher Desktop with the `demo` profile. See [Try AME on a laptop](guides/try-it-on-a-laptop.md) |
| `apps.<system>.deploy-staging` | Deploys the fake identities in `examples/staging` to the staging host, `ame-stg`, with the `staging` profile. Both boxes ship every skill in `skills/`, so a skill change can be checked there. It runs in a box that holds the staging credentials |
| `apps.<system>.metrics` | Prints the exit measurement for merged PRs and KM handoffs over one window. See [Measure the loop](#measure-the-loop) |
| `checks.<system>.metrics` | Runs `ame-metrics` with a fake `gh` and a scratch KM repo |
| `skills/ame-dev` | The skill that box agents follow to change AME: build on the builder, deploy to `ame-stg`, open a draft PR |

The checks exist only for `x86_64-linux` and `aarch64-linux`, because the box image is Linux only. On a Mac, run them through a Linux remote builder.

## Build a stack with `lib.mkAme`

```nix
ame.lib.mkAme {
  # The cluster's architecture. The box image carries Claude Code, which is unfree.
  pkgs = import nixpkgs {
    system = "x86_64-linux";
    config.allowUnfreePredicate = p: nixpkgs.lib.getName p == "claude-code";
  };
  profile = "homelab"; # or "staging" or "demo"
  identities.user-a = {
    git = { name = "User A"; email = "user-a@example.com"; };
    sshKeys = [ "ssh-ed25519 ..." ];
    layers = { orgs = [ "eng" ]; teams = [ "ame" ]; };
    # Optional. Only this identity's box gets these.
    egress = [ { to = [ { ipBlock.cidr = "10.0.0.5/32"; } ]; ports = [ { port = 22; protocol = "TCP"; } ]; } ];
    nixBuilders = [ "ssh-ng://nix-remote@10.0.0.5 x86_64-linux /run/ame/credentials/builder-key 4 1 kvm - <host key>" ];
    sshConfig = "Host ame-stg\n  HostName 10.0.0.6\n  User deployer\n  IdentityFile /run/ame/credentials/ame-stg-key\n";
    sshKnownHosts = [ "10.0.0.5 ssh-ed25519 ..." ];
    github = { installationId = 12345; repositories = [ "ame" "km" ]; };
    km.repo = "https://github.com/user-a/km.git"; # km.mode is "git" with a repo, else "local". "off" gives no ~/km.
  };
  # Needed when an identity sets github.installationId.
  githubApp.appId = 67890;
  layers = {
    company = ./layers/company.nix;
    org.eng = ./layers/org/eng.nix;
    team.ame = ./layers/team/ame.nix;
    personal.user-a = ./layers/personal/user-a.nix;
  };
}
```

Each layer is a Nix module with the options in [lib/layer.nix](../lib/layer.nix): `packages`, `skills`, `mcpServers`, `permissions`, `instructions`, `allowedModels`, `git` and `harness`. Lists add up across layers. An upper layer uses `lib.mkForce` where a lower layer must not win.

The result has these attributes:

| Attribute | What it is |
|---|---|
| `stacks.<login>` | A store path per identity. `managed/` mirrors `/etc/claude-code` (company, org and team layers), `user/` mirrors `~/.claude` (personal layer), `user-mcp.json` holds personal MCP servers, `etc/` holds `gitconfig`, `nix/nix.conf` and the ssh files, and `env/` holds the packages |
| `bundle` | One JSON `List` for `kubectl apply -f`: per identity a Namespace `u-<login>`, a Service and a StatefulSet `box-<login>` with a home PVC and a nix PVC on local-path, and a NetworkPolicy. On `homelab`, a ClusterRole `ame-box-owner` and a RoleBinding that gives it to `oidc:<oidcUser>` in its namespace (`oidcUser` defaults to the login). With `githubApp`, the token minter in `ame-system` and its Role in each namespace that gets a token |
| `manifests` | The same objects as a Nix list |
| `image` | The box image as a Docker archive. It holds every identity's stack, so all boxes run the same image |
| `imageRef` | `ame-box:<tag>`, the name the StatefulSets use. The tag is a hash of the image's inputs, so a change to any stack rolls the boxes |

| Profile | OIDC RoleBinding | Remote Control | Tailscale sidecar |
|---|---|---|---|
| `homelab` | Yes | On | Yes |
| `staging` | No | Off | No |
| `demo` | No | On | No |

## The box

There is no registry: the deploy step loads `image` into the node, and the StatefulSets use `imagePullPolicy: IfNotPresent`. The container starts as root, under `tini`, and the entrypoint does this:

1. It adds the identity as uid 1000 and gives it the home volume.
2. It links `/etc/claude-code` to the stack's managed scope.
3. It copies the personal layer's `settings.json` and `CLAUDE.md` into `~/.claude`, links its skills, and merges its MCP servers into `~/.claude.json`. The layer owns these paths, so edits made in the box last until the next restart. MCP servers that the user added stay.
4. It keeps the SSH host key on the home volume, so the key stays the same across restarts.
5. It starts a tmux session `main` as the identity. If Remote Control is on, a `remote-control` window runs `claude remote-control --spawn worktree --name box-<login>` in `~/work` and restarts it when it exits. Claude Code never saves trust for a home directory, so Remote Control runs in `~/work`. Answer its trust prompt one time for each box, and the answer stays on the home volume. Worktree mode needs a git repository, so if `~/work` has no commit yet, the entrypoint runs `git init` there and makes one empty commit. Files already in `~/work` stay as they are.
6. It runs sshd, which offers only ML-KEM key exchange and takes keys only from the stack's `authorized_keys`. Sessions get the stack's packages on `PATH`, the stack's gitconfig and the pod's `AME_*` variables. An SSH login opens a bash shell, not tmux. Run `tmux attach -t main` to reach the `main` session and its `remote-control` window.

Before the box starts, an init container copies the image's closure to the box's `nix` volume and registers it, as the box user. The box mounts that volume at `/nix`, so it runs single-user Nix and keeps its store across image updates. With `nixBuilders` set, `nix.conf` sends every build to the builders.

The box mounts the Secret `box-credentials`, if it exists, at `/run/ame/credentials`. If it holds `kubeconfig`, sessions get `KUBECONFIG`. The identity's `sshConfig` and `sshKnownHosts` become the system ssh files, and they name keys in that folder. The deploy's `secrets` files usually create `box-credentials`.

With `githubApp`, a minter in the `ame-system` namespace holds the App's private key, from the Secret `github-app`. Every 30 minutes it mints a token for each identity's `github.repositories` and writes it to the Secret `github-token` in the box namespace. In the box, `gh` and git read `/run/ame/github/token` on each call. The entrypoint deletes `~/.config/gh/hosts.yml` on every start, so no person's `gh` login stays in a box.

An identity's `km.mode` sets how the box keeps `~/km`. In `git` mode, a `km-clone` window clones `km.repo` (branch `main`) to `~/km` once the token works. In `local` mode, the entrypoint makes `~/km` from the KM template and it never pushes. In `off` mode, the box has no `~/km`. A box never changes an `~/km` that exists. Every write goes through `ame-km` in the box, which the `km` skill in `skills/km` describes. A `SessionStart` hook runs `ame-km sync` in the background, and prints `ame-km status` when something is wrong. `kmRepo` still works as an alias for `km.repo`, with a warning, for one release.

Each Claude Code session leaves a run record at `~/km/runs/<run-id>.md`, unless KM is off. The record names the ame commit of the deploy, if the deploy passed one. Its `charter` is the last charter id that the session named to `ame-handoff`, `ame-km charter-append`, `/resume` or `/handoff`. Without one, it is the session's last branch named like a charter id, `<issue>-<slug>`, after any prefix such as `claude/`. A `Stop` hook writes it after a turn ends, at most once every five minutes, with `end_reason: open`. A `SessionEnd` hook writes the final record. Both hand the work to a background worker, `ame-run-capture`, which writes through `ame-km`. A git `post-commit` hook logs the session's commits for the record. The record's body is the transcript, redacted in two passes. First, every value in the files that `/etc/ame/redact-sources` lists becomes `[REDACTED:ame-<file>]`. Then gitleaks scans the result offline, with its default rules, and each finding becomes `[REDACTED:<rule>]`. If a pass fails, or gitleaks still finds a secret afterwards, the record keeps only its metadata and says `redaction: failed`. The raw transcript stays under `~/.claude/projects`. The worker keeps its state and log under `~/.local/state/ame/runs/<run-id>`.

The `handoff` and `resume` skills in `skills/` move a charter's work to a fresh session. `/handoff` writes `handoffs/<charter-id>/<seq>-<run-id>.md` and a stage report. `/resume <charter-id>` reads the charter, the latest handoff note and the last three run records, states its first move and waits for the person. Then it writes the person's verdict to `handoffs/<charter-id>/<seq>-<run-id>.verdict-<resume-run-id>.yaml`. Both skills call `ame-handoff` in the box, which numbers notes, checks their fields, and writes through `ame-km`. With KM off, `/handoff` prints the note in the session, and `/resume` asks the person to paste it. A deployment ships the skills in a team layer, as `examples/stack/layers/team/ame.nix` does.

`ame-handoff log` reads the verdicts back as a log, the labeled data for judging handoffs later. It lists each handoff with its latest valid verdict, and checks every verdict file: the verdict, the gaps (a reject names at least one), the run ids against the file name, `decided_by` and `at`. Its summary counts handoffs, approvals, rejects, handoffs without a verdict, invalid verdicts and verdicts without a note. `--json` prints JSON lines, `--charter` and `--since` filter, and `--check` exits 1 when a handoff has no verdict or a verdict is invalid. It only reads `~/km`.

`ame-friction` turns what slowed a run down into GitHub issues with the label `friction`. `/handoff` runs it on the note's `friction` list, and the `ame-dev` skill runs it at the end of its work. Each issue names the run id, the charter (with a link to the charter's issue) and the box. An item whose title matches an open `friction` issue adds a comment there instead, so repeated friction shows up as a count. The run's text goes in a fenced block, and the title keeps only plain characters. Issues can be public, so an item that holds a value from the files in `/etc/ame/redact-sources`, or that gitleaks flags, is refused. One call files at most ten items. `--dry-run` prints what it would do. It uses the box's `gh`, so a box without a GitHub token can't file, and the skills list the items in the session instead.

`ame-charter new --issue <n>` drafts `charters/<n>-<slug>.md` from the KM template and the GitHub issue. The slug comes from the issue title, or `--slug`. `goal` and `constraints` come from `--goal` and `--constraint`, or from the issue's `## Goal` and `## Constraints` sections. Anyone can open an issue on a public repo, so these are a proposal: the charter is always `status: draft`, and the owner confirms the goal and constraints and sets `approved`. It writes through `ame-km charter-new`, the only way a run creates a charter. That command refuses an existing charter, an id that doesn't match, and any status but `draft`. With KM off, `ame-charter` adds the draft to the end of the issue body, between `<!-- ame-charter -->` markers, and leaves the rest of the body as it is. `--dry-run` prints the draft.

On `homelab`, a second container `tailscale` puts the box on the tailnet as `box-<login>`. It runs Tailscale in userspace mode, which hands inbound connections to sshd over the pod's loopback. It logs in one time with the key `authkey` from the Secret `tailscale-auth` in the box's namespace, and waits until that Secret exists. The node key stays on the pod's `tailscale-state` volume. The box container mounts neither. Pass `tailscaleLoginServer` to `lib.mkAme` for a control server other than Tailscale's own, such as headscale.

Company, org and team MCP servers must be remote (`http` or `sse`), because Claude Code's `managedMcpServers` takes only remote servers. A personal layer can add any server.

## Deploy with `lib.mkDeploy`

`lib.mkDeploy` builds a command that puts a `lib.mkAme` result on a cluster. Build it with the nixpkgs of the machine that runs the deploy, which can differ from the cluster's: a Mac deploys an `x86_64-linux` stack through its Linux builder.

```nix
apps.aarch64-darwin.deploy = {
  type = "app";
  program = nixpkgs.lib.getExe (ame.lib.mkDeploy {
    pkgs = nixpkgs.legacyPackages.aarch64-darwin;
    ame = myAme; # the lib.mkAme result
    # Prints a new one-time Tailscale auth key. Each new box gets one.
    tailscaleAuthKeyCommand = "ssh root@hs headscale preauthkeys create --user 2 --expiration 1h -o json | jq -r .key";
    # Optional. Each file decrypts to Kubernetes manifests, usually Secrets.
    secrets = [ ./secrets/ame/extra.yaml ];
    # So `nix run .#deploy` needs no flags.
    defaultFlags = [ "--load" "k3s" "--ssh" "admin@ame0" ];
  });
};
```

The command runs these steps:

1. It loads the box image into the cluster's container runtime, unless the node has it already. `--load k3s` runs `k3s ctr images import` on the node, which is the local machine or the `--ssh` host, and needs sudo without a password there. `--load nerdctl` fits Rancher Desktop, and `--load docker` fits a Docker runtime.
2. It decrypts each sops file in memory and pipes it to `kubectl apply`, so plaintext never reaches the store or disk.
3. It applies the bundle.
4. If `tailscaleAuthKeyCommand` is set, it runs the command for each box whose namespace has no `tailscale-auth` Secret, and stores the key in that Secret. The command gets the box's login in `AME_LOGIN`. The key never reaches the store or disk. A box keeps its node key, so it needs the Secret only for its first login. To give a box a new key, for example after its `tailscale-state` volume is lost, delete the Secret and deploy again.
5. It waits for each box's StatefulSet to roll out.

With `--context <ctx>` it runs `kubectl` locally against that context. Without it, `--load k3s` runs `k3s kubectl` on the node, and the other modes use the current context. `--dry-run` checks that the cluster answers and knows every kind in the bundle, and changes nothing. `--help` lists every flag. `--rev <sha>` passes the ame commit to each box as `AME_REV`, at apply time, so the image stays the same. The default is `$AME_DEPLOY_REV`, then the commit that the ame flake knows. A `path:` flake knows none. Run records and a new local `~/km` record it.

On Rancher Desktop, pass `--load nerdctl --context rancher-desktop`.

## Add an identity

With `tailscaleAuthKeyCommand` set, a new box needs one entry in `identities` and a deploy. The deploy makes the namespace, the box and its tailnet key. These steps stay outside AME:

1. If the profile uses OIDC, create the user in the OIDC provider. Set `oidcUser` when its user name differs from the GitHub login.
2. Install the GitHub App on the identity's account, set `github.installationId` and `github.repositories`, and sign in to Claude Code inside the box.

## Use it from a consumer repo

```nix
{
  inputs.ame.url = "github:jzweifel/ame";

  outputs = { nixpkgs, ame, ... }: {
    nixosConfigurations.ame0 = nixpkgs.lib.nixosSystem {
      modules = [
        ame.nixosModules.ame-host
        ./hosts/ame0
        {
          ame.host = {
            enable = true;
            k3sTokenFile = "/run/secrets/k3s-token";
            oidc = {
              enable = true;
              issuerUrl = "https://<oidc-provider>";
              clientId = "k3s";
            };
          };
        }
      ];
    };
  };
}
```

## Check it

This repo uses SHA-256 git objects, which the Nix git fetcher can't open yet. Use a `path:` flake reference for local commands:

```bash
nix build -L --no-link path:.#fast-checks  # lint, unit and eval checks, in a few minutes
nix flake check path:.                     # every check, VM tests included
```

The VM tests, `box` and `deploy`, need a builder with KVM and take 20 minutes or more. The `VM tests` workflow runs them on each pull request.

The `Trailer lint` workflow comments on each pull request. It says whether each commit carries a `Co-Authored-By` that names a model, `AME-Run: <uuid>` and `AME-Stack: <hash>`, and whether the body has a `Run record:` line with a run id, or `Run record: none (KM off)`. Other trailers in the same block, such as Entire's `Entire-Checkpoint`, do not change the result, but the trailers must sit in the last paragraph of the message. The co-author line must name the model and its version, such as `Claude Opus 5.5`, but only on pull requests opened after [#81](https://github.com/jzweifel/ame/pull/81) merged. On older ones, any co-author line with Anthropic's address passes. The script holds that number as `model_rule_pr`, so a fork that wants the rule sets its own. It updates its one comment on each push or edit, and never fails, so it never blocks a merge. It runs on `pull_request`. On a pull request from a fork, the token can't comment, so the lint writes its result to the run's summary instead. It fetches `ci/trailer-lint.sh` from the base commit and reads the commits and the body through the API. Run the same check by hand, without posting:

```bash
bash ci/trailer-lint.sh --repo <owner>/<repo> --pr <number>
```

With saved data (`--commits` and `--body`), add `--require-model` to ask for the model's name. Add `--summary` to get one JSON line in place of the comment: `{"commits": 3, "bad": 0, "record": "ok"}`. `record` is `ok` for a run id, `off` for `none (KM off)`, `unnamed` or `missing`.

## Measure the loop

`metrics` counts what the milestone exit gates measure, over one window of merged PRs:

```bash
nix run path:.#metrics -- --since 14d
nix run path:.#metrics -- --since 14d --after 2026-12-21T00:59Z --prs
nix run path:.#metrics -- --since 30d --until 398c0f4 --json
```

| Flag | Meaning |
|---|---|
| `--since <dur>` | The window ends now and is this long: `90m`, `36h`, `14d` or `2w`. The default is `14d` |
| `--after <time\|rev>` | Counts only what came later: an ISO time, or a commit SHA, which stands for its commit time. It only narrows the window |
| `--until <time\|rev>` | Counts only what came earlier, to repeat an old measurement |
| `--repo <owner/name>` | The repo. The default is this folder's GitHub remote |
| `--prs` | Lists each merged PR in the text output |
| `--json` | Prints one JSON object, with each PR under `prs` |

It prints:

- **Merged PRs**, and how many an App opened with the trailers on every commit, with their share. These count as AME runs. It also prints the share of PRs from any author with trailers, apart, because a person's PR can carry trailers too. It runs `ci/trailer-lint.sh --summary` on each PR, so it counts by the lint's rules, and it asks for a model's name only where the lint does.
- **PRs opened by a GitHub App**, such as the AME App.
- **PRs whose body links a run record** by its run id. `Run record: none (KM off)` passes the lint, but it links no record, so it is counted apart.
- **`/review-time <minutes>` comments** on those PRs, from people only. Write it at the start of a line, in a PR comment or in the body of a review, such as the approval. A comment on a line of the diff doesn't count, and neither does a bot's. If a PR has several, they add up: 2 minutes and then 1 count as 3. To correct a time, edit the comment or review that holds it. A new one adds to it.
- **Handoffs** from `ame-handoff log`: notes made in the window, how many have a valid verdict, and the verdict files on them. A verdict counts with its note, so a note made before `--after` doesn't count, even if its verdict came later.

It reads GitHub with the `gh` on `PATH` and KM from `AME_KM_DIR`, or `~/km`. It makes three API calls per merged PR, so a long window takes a minute. Exit 2 means a bad argument and 4 means GitHub failed.
