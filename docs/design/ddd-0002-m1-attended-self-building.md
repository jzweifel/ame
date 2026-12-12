# DDD-0002: M1 seed and attended dogfooding loop

- Status: Draft
- Date: 2026-12-12
- Parent: HLD-0001
- Source: [AME roadmap: building itself after M0](https://claude.ai/artifact/JTtgqoxSrYJ3RazH38cZvN)
- Decisions: PDR-0008, PDR-0010, PDR-0011, ADR-0011, ADR-0012, ADR-0022 to ADR-0026

Scope: M1 makes AME the place where AME is built, with the owner present for every run. The owner builds a small seed by hand. Agents in AME boxes then build seven features that make later agent work cheaper. Everything runs on the personal plan in subscription mode. Nothing runs unattended.

The seed has five parts:

1. A staging VM, `ame-stg`, that agents deploy to (ADR-0023).
2. A remote Nix builder for checks and VM tests (ADR-0026).
3. A `team/ame` layer with the `ame-dev` skill and the permissions that agents need.
4. KM v0: one private git repo at `~/km` in each box, a stopgap until the KM service exists (ADR-0022).
5. CODEOWNERS and branch protection on the constitutional paths (ADR-0024).

Agents then build these features, in this order:

1. A staging smoke test.
2. Run record capture, with pass-1 secret redaction.
3. The `/handoff` and `/resume` skills.
4. A handoff verdict log.
5. A trailer lint Action that comments and never blocks.
6. Friction capture as GitHub issues.
7. A charter generator.

M1 is done when the exit criteria in the roadmap hold. The "Exit measurement" table under APIs says how each one is measured.

## Data Model

### Hosts and clusters

| Host | Role | Who deploys to it | Identities |
|---|---|---|---|
| ame0 | Runs the real boxes for user-a and user-b | The owner, by rebuilding `<homelab-repo>` at a pinned `ame` tag | user-a, user-b |
| ame-stg | Runs the same `ame-host` module with a `staging` profile | Agents, with `nix run .#deploy -- --context ame-stg` | Fake: `stg-a`, `stg-b` |
| Builder VM | Runs `nix flake check` and NixOS VM tests for boxes | Nobody: boxes send builds to it over SSH | None |

All three hosts are NixOS VMs on the hypervisor, defined in `<homelab-repo>`. ame-stg holds no real logins, secrets or data. It can be wiped and rebuilt at any time.

The `staging` profile differs from `homelab` in three ways:

- It uses the fake identities `stg-a` and `stg-b`, with SSH keys from a test keypair in the repo.
- Its boxes skip Remote Control, because nothing signs in to Claude on staging.
- Its OIDC flags are off, so the deploy uses a cluster-admin kubeconfig for ame-stg.

### Box credentials for M1

| Credential | Where it lives in the box | Scope | Source |
|---|---|---|---|
| Kubeconfig | `~/.kube/config`, one context named `ame-stg` | cluster-admin on ame-stg only | sops secret in `<homelab-repo>`, mounted read-only |
| Builder key | `~/.ssh/ame-builder`, Ed25519 | Login as `nix-remote` on the builder VM only | sops secret, one key per box |
| GitHub | `gh auth login`, typed by the owner (M0) | The identity's account | Never in sops (ADR-0016) |
| Claude | `claude auth login`, typed by the owner (M0) | The personal plan | Never in sops |

The kubeconfig has no context for ame0, and nothing in the box can create one, because the box has no ame0 credentials. The builder key is a classical signature key, which ADR-0013 allows as a tracked exception. The builder's sshd offers only ML-KEM key exchange, the same as ame0.

### The `team/ame` layer

The layer lives in `<homelab-repo>` at `layers/team/ame.nix`. Both identities' stacks include it.

| Option | M1 value |
|---|---|
| `instructions` | Points agents to the repo's own `CLAUDE.md` and to `~/km/charters/` |
| `skills` | `ame-dev`, `handoff`, `resume`, shipped from `skills/` in the `ame` repo |
| `permissions.allow` | `nix` (build, flake check, run), `kubectl --context ame-stg`, `gh` (issue, pr create, pr view) |
| `permissions.deny` | `kubectl` without `--context ame-stg`, `gh pr merge`, `gh pr review`, `gh api` calls to review or merge endpoints |
| `packages` | `gitleaks`, `kubectl`, `yq` |
| Nix settings | `builders = ssh-ng://nix-remote@<builder> x86_64-linux ~/.ssh/ame-builder` and `builders-use-substitutes = true` |

In-box rules are advisory (ADR-0007). The real guard is that the box holds no ame0 credentials, and that branch protection needs a human approval.

### KM v0 layout

KM v0 is one private git repo (the personal circle), cloned at `~/km` in each box. Each folder maps to one document collection in the future KM service. Frontmatter maps to document metadata. Nobody edits a file in another run's folder.

```text
~/km/
  charters/<charter-id>.md
  handoffs/<charter-id>/<seq>-<run-id>.md
  handoffs/<charter-id>/<seq>-<run-id>.verdict.yaml
  runs/<run-id>.md
  reports/<charter-id>/<date>-<run-id>.md
  templates/charter.md
  templates/handoff.md
```

A `<charter-id>` is `<issue-number>-<slug>`, for example `42-staging-smoke-test`. A `<run-id>` is the Claude Code session id, the same value as the `AME-Run` trailer (ADR-0008).

### Charter

| Field | Meaning |
|---|---|
| `id` | The charter id |
| `issue` | The GitHub issue it comes from, as `<owner>/<repo>#<n>` |
| `goal` | One or two sentences that say what done looks like |
| `constraints` | What the agent must not do or change |
| `decisions` | Decisions made so far, each with its date and who made it |
| `open_questions` | Questions that block or shape the work |
| `phase` | Current phase, for example `design`, `build` or `verify` |
| `model` | Model for the current phase, limited by `allowedModels` in the layers |
| `status` | `draft`, `approved`, `active`, `done` or `dropped` |

The coordinator writes a charter as `draft`. Only the owner moves it to `approved`. Agents may append to `decisions` and `open_questions`, but they don't change `goal` or `constraints`.

### Handoff note and verdict

| Field | Meaning |
|---|---|
| `charter` | The charter id |
| `seq` | Handoff number within the charter, starting at 1 |
| `from_run` | The run id of the session that is ending |
| `reason` | `context` (context ran long), `phase` (phase changed) or `model` (model switch, which is always a recycle) |
| `state` | What is done, with commits and PR links |
| `next_move` | The first thing the fresh session will do |
| `open_questions` | Anything the fresh session must ask before it acts |
| `friction` | Items that slowed the session down, one line each |

The verdict file sits beside its handoff note:

| Field | Meaning |
|---|---|
| `verdict` | `approve` or `reject` |
| `gaps` | What the fresh session missed or got wrong, one item each, or empty on a clean approve |
| `to_run` | The run id of the fresh session that stated its first move |
| `decided_by` | Always the owner in M1 |
| `recorded_by` | The run id of the session that wrote this file |
| `at` | Timestamp |

The verdict log is the labeled data for the M2 shadow judge, so a reject must name at least one gap.

### Run record

`~/km/runs/<run-id>.md` holds YAML frontmatter and a body.

| Field | Meaning |
|---|---|
| `run_id` | The Claude Code session id |
| `identity` | `user-a` or `user-b` |
| `box` | `box-<login>` |
| `charter` | The charter id, or empty for an ad hoc session |
| `stack` | The `AME-Stack` hash |
| `model` | The model or models used |
| `started`, `ended` | Timestamps |
| `end_reason` | The reason from the `SessionEnd` hook |
| `commits` | Commit SHAs made in the session, with their trailers |
| `prs` | PR URLs opened or updated in the session |
| `smoke` | The last smoke test result, if any |
| `redaction` | `ok` with counts per rule, or `failed` |

The body is the redacted transcript, rendered as Markdown. The raw transcript stays only on the box PVC under `~/.claude/projects`.

### Constitutional paths

The `ame` repo's `.github/CODEOWNERS` names the owner for these paths. Branch protection on `main` requires a code owner review and a review of the most recent push.

| Path | Why it is constitutional |
|---|---|
| `.github/CODEOWNERS`, `.github/workflows/` | Changing them changes who reviews and what runs on PRs |
| `hooks/` | The provenance hooks that write trailers and run records |
| `modules/ame-host.nix` | Host security settings: PQ key exchange, secrets encryption, OIDC |
| `layers/company/`, `layers/org/` | Upper layers, if example or default layers ship in this repo |
| `docs/adr/`, `docs/pdr/` | Decision records |
| `.sops.yaml` | Secrets recipients and rules |

The upper layers and secrets of a deployment live in `<homelab-repo>`, which gets the same CODEOWNERS rules for `layers/company/`, `layers/org/`, `secrets/` and `.sops.yaml`.

## APIs

| Interface | Shape |
|---|---|
| `nix run .#deploy -- --context ame-stg --profile staging` | Same deploy app as M0. The `staging` profile picks fake identities and turns off Remote Control and OIDC |
| `nix run .#smoke -- --context ame-stg [--identity stg-a]` | Deploys, waits for the box pod to be Ready (timeout 300 s), runs `claude --version` in it, and checks that `/etc/claude-code/managed-settings.json` matches the rendered layers. Prints one JSON line and exits 0 on pass, 1 on deploy failure, 2 on timeout, 3 on a wrong Claude Code version, 4 on a layer mismatch |
| `ame-dev` skill | Steps for an AME change: read the charter, build, run `nix flake check` on the builder, deploy to ame-stg, run the smoke test, open a draft PR |
| `SessionEnd` hook `ame-run-capture` | Reads the hook JSON on stdin (`session_id`, `transcript_path`, `reason`). Redacts, then writes `~/km/runs/<run-id>.md`, commits it to the KM repo and pushes |
| Redaction pass 1 | First, exact-match replacement of every value from AME-mounted secret files, listed in `/etc/ame/redact-sources`. Then `gitleaks detect --no-git` on the result. Each match becomes `[REDACTED:<rule>]` |
| `/handoff` skill | Writes the handoff note against the charter, files friction issues, writes a stage report, then tells the owner to end the session |
| `/resume <charter-id>` skill | Reads the charter, the latest handoff note and the last three run records. States its understanding and first move, then waits. Once the owner answers, it writes the verdict file |
| Trailer lint | GitHub Action on `pull_request`. Checks each commit for `Co-Authored-By`, `AME-Run: <uuid>` and `AME-Stack: <hash>`. Checks the PR body for a `Run record:` line. Posts or updates one comment, and always exits 0 |
| Friction issues | `gh issue create --label friction`, with a title, the run id and the charter id. The `/handoff` skill and the end of the session both use it |
| Charter generator | The coordinator starts a thread on a box. The thread runs `ame-charter new --issue <n>`, which copies `templates/charter.md` to `charters/<id>.md`. It fills the fields from the issue and the project chat, and commits the charter as `draft` |
| `/review-time <minutes>` | A PR comment by the owner that records review time for the M2 baseline |
| `nix run .#metrics -- --since 14d` | Reads merged PRs through `gh api` and prints the exit measurements below |

### Exit measurement

| Roadmap exit criterion | How it is measured |
|---|---|
| At least 10 merged PRs, and at least 70% of merges over the last two weeks, come from AME runs with valid trailers | `metrics` counts merged PRs whose commits all pass the trailer lint rules |
| Each of those PRs links to a run record, and the owner can get from a PR to its transcript in under a minute | The trailer lint checks the `Run record:` line. The owner times a sample of five PRs |
| Agents deployed every change to ame-stg, and none touched ame0 | Each run record has a passing `smoke` result. The ame0 API server audit log shows no requests from box service accounts or box IPs |
| At least 20 handoffs went through `/handoff`, each with a logged verdict | `metrics` counts the verdict files in `~/km/handoffs/` |
| One bad change was caught on staging, and one ame0 rollback to the previous tag was rehearsed | The owner records both in a stage report under `reports/m1/` |
| A manual at-rest scan of KM finds no secrets | `gitleaks detect` over the whole `~/km` history |
| The owner records review time per PR | `metrics` reads the `/review-time` comments |

## Sequence Diagrams

**The M1 dogfooding loop**

```mermaid
sequenceDiagram
  participant O as Owner
  participant C as Coordinator (Claude project)
  participant T as Thread on box-user-a or box-user-b
  participant B as Builder VM
  participant S as ame-stg
  participant G as GitHub
  O->>C: pick issue #n
  C->>T: start thread (Remote Control, own worktree)
  T->>T: ame-charter new, commit draft to ~/km
  O->>C: approve charter
  T->>T: read charter and ame-dev skill, write code
  T->>B: nix flake check (remote build)
  B-->>T: pass
  T->>S: nix run .#deploy --context ame-stg
  T->>S: nix run .#smoke
  S-->>T: exit 0
  T->>G: push branch, open draft PR with trailers and run record link
  G->>G: CI and trailer lint comment
  O->>G: review from the run record, merge
  Note over T: SessionEnd hook writes ~/km/runs/<run-id>.md
  T->>G: friction issues (label friction)
```

**Handoff and resume**

```mermaid
sequenceDiagram
  participant O as Owner
  participant A as Old session
  participant K as ~/km
  participant N as Fresh session
  A->>K: /handoff writes handoffs/<id>/<seq>-<run>.md
  A->>K: stage report and friction issues
  O->>A: end session
  O->>N: start thread with /resume <charter-id>
  N->>K: read charter, handoff, last 3 runs
  N-->>O: understanding and first move, then wait
  alt approve
    O->>N: approve
    N->>K: verdict approve
    N->>N: continue
  else reject
    O->>N: reject, with gaps
    N->>K: verdict reject, gaps
    N->>A: owner reopens old session or fixes the handoff note
  end
```

**Run capture with redaction**

```mermaid
sequenceDiagram
  participant CC as Claude Code
  participant H as ame-run-capture
  participant R as Redactor
  participant K as ~/km
  CC->>H: SessionEnd (session_id, transcript_path, reason)
  H->>R: transcript
  R->>R: exact-match AME secrets, then gitleaks
  alt redaction ok
    R-->>H: redacted text, counts per rule
    H->>K: write runs/<run-id>.md, commit, push
  else redaction failed
    R-->>H: error
    H->>K: write metadata only, redaction failed
  end
```

**Promote to ame0 and roll back**

```mermaid
sequenceDiagram
  participant O as Owner
  participant G as GitHub (ame repo)
  participant L as homelab repo
  participant V as ame0
  O->>G: merge PR, tag vX.Y.Z
  O->>L: bump ame input to vX.Y.Z
  O->>V: nixos-rebuild switch, then deploy
  alt ame0 broken
    O->>L: revert the input to the previous tag
    O->>V: nixos-rebuild switch, then deploy
  end
```

## Error Handling

| Failure | Handling |
|---|---|
| An agent tries to deploy to ame0 | The box has no ame0 context or credentials, so `kubectl` fails. The deny rule also stops the attempt in-box |
| An agent tries to approve or merge a PR with the box's `gh` login | Deny rules stop it in-box. Branch protection needs a code owner review and a review of the latest push. The owner merges only from outside the boxes. This stays a known gap until the widening App and gitsign arrive in M2 (see Risks) |
| ame-stg is broken by an agent's change | This is the expected case. The smoke test fails, the PR stays draft, and the owner or the agent rebuilds ame-stg from `main` |
| ame-stg drifts from ame0 | Both import the same `ame-host` module. Only the profile differs. The rollback rehearsal checks that the hosts still match |
| The builder is offline | `nix flake check` falls back to evaluation only. The agent says so in the PR, and the PR can't leave draft until a full check passes |
| The smoke test times out | Exit code 2. The agent attaches `kubectl describe` output for the box pod to the run record and stops for the owner |
| `gitleaks` is missing or fails | The run record keeps only its metadata, with `redaction: failed`. The transcript is never written unredacted |
| The KM push fails, for example because of a conflict | Each run writes only its own files, so a rebase and retry is enough. After three failures the record stays committed locally and is flagged in the next session |
| A session ends without `/handoff`, for example by a crash or by Remote Control timing out | The run record still exists. `/resume` falls back to the charter and the last run records, and says that no handoff note was found |
| The owner rejects a handoff | The fresh session doesn't retry silently (PDR-0008). The owner reopens the old session or edits the handoff note. Then `/resume` runs again |
| A PR has missing or malformed trailers | Trailer lint posts a comment. It never blocks in M1. The PR doesn't count toward the 70% gate |
| Plan usage is near its limit | Concurrent attended threads stay at three or fewer. The owner watches `/status`. Heavy work waits for API mode in M3 |
| A charter changes its goal mid-run | Only the owner can change `goal` or `constraints`. The agent writes the change as an open question and stops |

### Risks

| Risk | Mitigation |
|---|---|
| Both identities belong to the owner, and each box holds a `gh` login. An agent in one box could approve a PR authored by the other identity, which defeats code owner review | Deny rules in the layer (advisory). A weekly check compares PR reviews against run records and flags any review made during an active box session. M2 can replace box `gh` logins with a GitHub App token that has no review permission |
| The builder trusts `nix-remote` as a trusted user, which is root-equivalent on the builder | The builder holds no secrets and no persistent data. It is rebuilt from `<homelab-repo>` |
| KM v0 is a git repo, which ADR-0022 replaces | Folders and frontmatter map one-to-one to collections and metadata, so a migration script can import it |
| The coordinator lives outside AME (ADR-0025), so its decisions live in project chat | Charters record each decision with its date, and stage reports copy the coordinator's summary into KM |
