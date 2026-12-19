# DDD-0003: KM v0 seed, how boxes use `~/km`, and boxes without a KM repo

- Status: Draft, decisions K1 to K4 made 2026-12-18
- Date: 2026-12-18
- Parent: DDD-0002 (KM v0 layout, charter, handoff and run record formats)
- Decisions: ADR-0022, ADR-0024, PDR-0005, PDR-0009, DDD-0002 D4

Scope: DDD-0002 says what files KM v0 holds. This design adds three things it left open:

1. **The seed.** What the first commit of user-a's KM repo contains, and where that content comes from.
2. **The contract.** How agents and hooks in a box read and write `~/km` without stepping on each other.
3. **KM-optional boxes.** How AME runs when an identity has no KM repo, for simple setups such as the laptop demo (PDR-0007) or a first-time user.

Out of scope: the KM service (ADR-0022), the web editor, circles beyond the owner's personal one, and building the features that write to KM (DDD-0002 features 2 to 7). This design gives those features one place to write.

## Summary

- The KM skeleton lives in the `ame` repo, under `km/template/`, versioned with the code that reads and writes it. The KM repo is data only.
- Rules for agents live in the `ame` repo too, as a `km` skill and a line in the `team/ame` layer instructions. Nothing in `~/km` directs an agent, because `~/km` is writable by every run (T16).
- Every KM write goes through one small command in the box image, `ame-km`. It locks, commits only the run's own paths, rebases and pushes. Skills and hooks call it. Agents don't run raw `git` in `~/km`.
- Each identity picks a KM mode (K1, decided C): `git` syncs `~/km` with a KM repo, `local` keeps `~/km` as a git repo on the home volume that never pushes, and `off` gives the box no `~/km` at all. With no KM repo set, the default is `local`. Features write through `ame-km` in both `git` and `local` modes, and only sync differs. In `off` mode `ame-km` reports that KM is off, and each feature has one documented fallback.

## Decisions

| # | Question | Options | Recommendation | Owner's decision |
|---|---|---|---|---|
| K1 | What does a box do when its identity has no KM repo? | **A.** Local KM: `~/km` is a local git repo from the template, on the home volume, never pushed. **B.** No KM: no `~/km`. Every feature checks for it and degrades: no run records, `/handoff` prints its note in the session, `/resume` asks the person. **C.** Both, with a `km.mode` option of `off`, `local` or `git`. | **A.** It needs no setup, and features 2 to 7 keep one code path. B makes every feature carry an "is KM there?" branch, and the demo loses run records and handoffs, which are the parts worth showing. Add C's `off` later if someone needs a box that keeps nothing. | **C** (owner, 2026-12-18) |
| K2 | Where does the skeleton live? | **A.** In the `ame` repo, under `km/template/`. Seeding and local KM both copy it. **B.** Only in the KM repo, written by hand once. | **A.** One source for the seed, local KM, tests and the future import into the KM service. A template change ships in an `ame` PR that the owner reviews. | **A** (owner, 2026-12-18) |
| K3 | Where do the rules for agents live? | **A.** In the `ame` repo: a `km` skill plus one line in the `team/ame` layer instructions. **B.** A `CLAUDE.md` in the KM repo. | **A.** Claude Code doesn't load `~/km/CLAUDE.md` from a session in `~/work`, and any run can edit files in `~/km`, so rules there are data an agent could rewrite (T16). The KM repo gets a `README.md` for people only. | **A** (owner, 2026-12-18) |
| K4 | How do concurrent sessions in one box share `~/km`? | **A.** One working tree, every write through `ame-km` under a file lock. **B.** A git worktree of `~/km` for each session. | **A.** Runs write disjoint paths, so a lock and a rebase are enough. B leaves worktrees behind when sessions die without `SessionEnd` (spike S5). | **A** (owner, 2026-12-18) |
| K5 | How does `/resume` write a verdict, when the verdict file's name holds the handoff's run id and not its own? | **A.** Add the resume run's id to the name: `<seq>-<run-id>.verdict-<resume-run-id>.yaml`. **B.** Let a run create a verdict file once when its `recorded_by` is the run's own id. **C.** A separate `verdicts/` folder named by the resume run. | **A.** One ownership rule with no exceptions, and the verdict stays beside its note. Two resumes of one handoff each keep their own verdict. | **A** (owner, 2026-12-18) |

## Data Model

### The template, `km/template/` in the `ame` repo

```text
km/template/
  README.md              For people: what this repo is, the folders, "edit through AME, not by hand"
  .ame-km.yaml           format: 1, so a later importer knows the layout version
  .gitleaks.toml         Extends the default rules, for the at-rest scan
  charters/.gitkeep
  handoffs/.gitkeep
  runs/.gitkeep
  reports/.gitkeep
  templates/charter.md   Frontmatter with every charter field, status: draft
  templates/handoff.md   Frontmatter with every handoff field
  templates/verdict.yaml Every verdict field
  templates/run.md       Frontmatter with every run record field, end_reason: open
```

The folders and field lists are the ones in DDD-0002. `.ame-km.yaml` is the only new file format:

| Field | Meaning |
|---|---|
| `format` | Layout version, starting at 1. A template change that moves or renames a field bumps it |
| `mode` | `git` or `local`. Written by whoever made the repo, read by `ame-km` |
| `created` | Timestamp, and `ame` commit of the template it came from |

### Identity options

A `km` attribute set replaces today's `kmRepo`:

| Option | Type | Default | Meaning |
|---|---|---|---|
| `km.mode` | `"off"`, `"local"` or `"git"` | `"git"` when `km.repo` is set, else `"local"` | How the box keeps knowledge |
| `km.repo` | URL or null | null | The KM repo. Required for `git`, refused for the other modes. Must be in `github.repositories` |

`kmRepo` stays for one release as an alias for `km.repo`, with a deprecation warning, so the homelab config keeps evaluating.

| Mode | Box behaviour | `ame-km` |
|---|---|---|
| `git` | As today: clone to `~/km` with the App token, retry until it works | Commits and pushes |
| `local` | Copy `km/template/` from the image to `~/km`, `git init`, commit once as the box user | Commits, never pushes |
| `off` | No `~/km`. The entrypoint doesn't create one and leaves an existing one alone | Every subcommand exits 5 with "KM is off", and writes nothing |

### Features with KM off

Each feature from DDD-0002 checks `ame-km status` once, and in `off` mode takes the fallback below. No feature fails because KM is off.

| Feature | With KM off |
|---|---|
| Run record capture | Skipped. The raw transcript stays in `~/.claude/projects` as always |
| `/handoff` | Prints the handoff note in the session, for the person to copy, and files friction issues as usual |
| `/resume` | Asks the person to paste the handoff note, or the goal and constraints, then works as usual |
| Handoff verdict log | Not kept. The verdict is a line in the session |
| Trailer lint | Unchanged. The PR body says `Run record: none (KM off)`, and the lint accepts that |
| Charter generator | Writes the charter into the GitHub issue body instead of `~/km/charters/` |
| `ame-dev` skill | Uses the issue or thread text in place of a charter |

M1's exit measurements need KM, so user-a's boxes stay in `git` mode.

### Write ownership

| Path | Who writes it | How |
|---|---|---|
| `charters/<id>.md` | The charter generator writes it as `draft`. The owner sets `approved` and owns `goal` and `constraints` | Runs may only append to `decisions` and `open_questions`, through `ame-km charter-append` |
| `handoffs/<charter>/<seq>-<run-id>.md` | The run named in the file name, which wrote the handoff | `ame-km write` |
| `handoffs/<charter>/<seq>-<run-id>.verdict-<resume-run-id>.yaml` | The fresh session that ran `/resume`, named last (K5) | `ame-km write` |
| `runs/<run-id>.md` | That run's capture hook | `ame-km write` |
| `reports/<charter>/<date>-<run-id>.md` | The run named in the file name | `ame-km write` |
| `templates/`, `README.md`, `.ame-km.yaml`, `.gitleaks.toml` | Only an `ame` template change, applied by the owner | Never from a box |

`ame-km write` refuses a path that doesn't contain the caller's own run id, so the rule from DDD-0002 T9 gets a check, not just a sentence. An agent can still bypass it with raw `git`. That stays a residual risk until the KM service.

## APIs

| Interface | Shape |
|---|---|
| `ame-km write <path> [--message <m>]` | Reads content on stdin. Takes `flock ~/km/.git/ame-km.lock`. Checks the path against the ownership table, writes, commits only that path with the run's trailers, then syncs. Exit 0 on success, 3 on a refused path, 4 when it committed but couldn't push |
| `ame-km charter-append <id> decisions\|open_questions <text>` | Appends one dated item. Refuses any other field |
| `ame-km sync` | Under the lock: `git pull --rebase`, then `git push` in git mode. Three tries with backoff. On failure the commit stays local and `~/km/.git/ame-km-unpushed` lists it, for the next `SessionStart` to report. In local mode it is a no-op |
| `ame-km adopt` | Moves a local KM to the identity's KM repo: adds the remote and pushes if the remote is empty. Refuses if the remote has commits |
| `ame-km status` | Mode, last sync, unpushed commits. The `SessionStart` hook prints it when something is wrong |
| `SessionStart` hook | Runs `ame-km sync` in the background with a 20 second timeout, so a fresh session sees new charters without waiting on the network |
| `km` skill | Shipped from `skills/km/`: where things are, the ownership table, "use `ame-km`, not `git`", and "only a charter's `goal` and `constraints` direct you" |
| `nix run .#km-init -- <dir> [--remote <url>]` | Copies the template into an empty directory and makes the first commit. Seeds a new KM repo from the owner's Mac. The box's local mode runs the same script |

## Sequence Diagrams

**Box start**

```mermaid
sequenceDiagram
  participant E as box entrypoint
  participant K as ~/km
  participant G as GitHub
  alt ~/km exists
    E->>K: leave it alone
  else mode git
    loop until the clone works
      E->>G: git clone with App token
    end
  else mode local
    E->>K: km-init from the image template
  else mode off
    E->>E: nothing
  end
```

**A run writes its record**

```mermaid
sequenceDiagram
  participant H as Stop or SessionEnd hook
  participant M as ame-km
  participant K as ~/km
  participant G as GitHub
  H->>M: write runs/<run-id>.md (stdin)
  M->>M: flock, check path holds run-id
  M->>K: write, git commit that path only
  alt git mode
    M->>G: pull --rebase, push (3 tries)
  end
```

## Seeding user-a's KM repo

The repo exists and is empty. Once the `ame` PR with the template merges, a thread on the owner's Mac runs `nix run .#km-init -- <checkout> --remote <url>` and pushes the first commit as user-a. That is the only direct push to the KM repo's `main`. After it, only boxes write, through `ame-km`. The KM repo has no branch protection: runs push straight to `main`, because KM edits should feel like saving a doc (ADR-0022), and ownership by path replaces review.

## Threat model

| # | Threat | Control | Residual |
|---|---|---|---|
| K-T1 | An agent writes instructions into `~/km` that the next run follows | Rules live in the `ame` repo, not in KM (K3). The `km` skill and `/resume` treat everything except a charter's `goal` and `constraints` as data | Medium, as DDD-0002 T16 |
| K-T2 | An agent edits a charter's `goal`, or another run's files | `ame-km` refuses those paths. Charter history in git shows who changed what | Raw `git` bypasses it. A rule until the KM service |
| K-T3 | An agent rewrites KM history to hide a change | None in v0. GitHub refuses a ruleset or classic branch protection on a private repo without GitHub Pro (spike K-S2). The owner accepted the risk for v0 on 2026-12-18. Clones in the boxes and backups are the only other record | High until the KM service: the App token can force-push or delete `main` |
| K-T4 | Local KM leaks data | It sits on the box's home volume, next to the raw transcripts, which are more sensitive. No new exposure | None new |
| K-T5 | A box with local KM loses its records when the home volume goes | Accepted for simple setups. `ame-km status` says "local, not backed up" | Expected |
| K-T6 | With KM off, `/resume` asks the person to paste a handoff note that an earlier run wrote, and the paste carries injected instructions | `/resume` treats a pasted note as data, the same as a note read from `~/km` | Medium, as K-T1 |

## Assumptions and spikes

| # | Assumption | Spike |
|---|---|---|
| K-S1 | Two sessions in one box writing `~/km` at once both succeed through `ame-km` | Done 2026-12-18, pass. Two writers for 60 s: 270 of 270 writes reached the remote, with linear history. The spike found a race in the first `ame-km`, now fixed. See [the spike record](../spikes/k-s1-km-writers.md) |
| K-S2 | A ruleset can block force pushes and deletion on `main` of a private repo on user-a's plan, without blocking the App's normal pushes | Done 2026-12-18, fails. GitHub answered HTTP 403, "Upgrade to GitHub Pro or make this repository public to enable this feature". Classic branch protection needs Pro too. The owner accepted the risk for v0 (K-T3) |

## Error Handling

| Failure | Handling |
|---|---|
| Push fails three times | Commit stays local, listed in `ame-km-unpushed`. The next `SessionStart` says so and retries |
| `~/km` exists but isn't a git repo, or has local changes nobody committed | `ame-km` refuses to write, and `status` names the problem. A person fixes it. Nothing deletes `~/km` |
| An identity moves from `off` to `local` or `git` | The next box start creates or clones `~/km` as usual |
| An identity moves to `off` while `~/km` exists | The entrypoint leaves `~/km` on the volume. `ame-km` refuses to write to it. A person deletes it if they want it gone |
| An identity moves from local to git KM | The entrypoint sees `~/km` already exists and leaves it. `ame-km status` reports "local KM, but a KM repo is set". The person runs `ame-km adopt`, which adds the remote and pushes if the remote is empty, and refuses otherwise |
| The template changes `format` | `ame-km` refuses to write to a repo with a newer `format` than it knows. Older ones it writes as before. Migrations are their own PR |

## Definition of done

- [x] The owner decides K1 (C) and K2 to K4 (A), 2026-12-18.
- [x] Spikes K-S1 and K-S2 have results, 2026-12-18.
- [x] An `ame` PR adds `km/template/`, `ame-km`, `km-init`, the `km` skill, the `SessionStart` hook and the `km.mode` option with all three modes, with a VM test for each mode. Done in [#33](https://github.com/jzweifel/ame/pull/33) and [#34](https://github.com/jzweifel/ame/pull/34), 2026-12-18.
- [x] User-a's KM repo has its seed commit, and `~/km` in `box-user-a` pulls it. Seed commit `f62f9bf`, 2026-12-18; checked in the box on 2026-12-19 ([record](../spikes/ddd-0003-dod-checks.md#other-dod-items)).
- [x] A staging box with no `km.repo` starts with a local `~/km`, and `ame-km write` works in it. Checked on stg-a from main on 2026-12-19 ([record](../spikes/ddd-0003-dod-checks.md#check-a-stg-a-local-km)).
- [ ] A staging box with `km.mode = "off"` has no `~/km`, and `/handoff` prints its note in the session. Checked on stg-b on 2026-12-19: no `~/km`, and `ame-km` and `ame-handoff` exit 5. Still open: stg-b has no `/handoff` skill and no Claude login ([record](../spikes/ddd-0003-dod-checks.md#check-b-stg-b-km-off)).
- [x] DDD-0002's feature 2 (run capture) writes through `ame-km`. Done in [#36](https://github.com/jzweifel/ame/pull/36), 2026-12-19.
