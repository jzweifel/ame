# DDD-0003: KM v0 seed, how boxes use `~/km`, and boxes without a KM repo

- Status: Draft, for the owner's review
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
- With no KM repo, the box makes a **local KM**: `~/km` is a git repo on the home volume, from the same template, that never pushes. Every feature keeps one code path. Only sync differs.

## Decisions

| # | Question | Options | Recommendation | Owner's decision |
|---|---|---|---|---|
| K1 | What does a box do when its identity has no KM repo? | **A.** Local KM: `~/km` is a local git repo from the template, on the home volume, never pushed. **B.** No KM: no `~/km`. Every feature checks for it and degrades: no run records, `/handoff` prints its note in the session, `/resume` asks the person. **C.** Both, with a `km.mode` option of `off`, `local` or `git`. | **A.** It needs no setup, and features 2 to 7 keep one code path. B makes every feature carry an "is KM there?" branch, and the demo loses run records and handoffs, which are the parts worth showing. Add C's `off` later if someone needs a box that keeps nothing. | |
| K2 | Where does the skeleton live? | **A.** In the `ame` repo, under `km/template/`. Seeding and local KM both copy it. **B.** Only in the KM repo, written by hand once. | **A.** One source for the seed, local KM, tests and the future import into the KM service. A template change ships in an `ame` PR that the owner reviews. | |
| K3 | Where do the rules for agents live? | **A.** In the `ame` repo: a `km` skill plus one line in the `team/ame` layer instructions. **B.** A `CLAUDE.md` in the KM repo. | **A.** Claude Code doesn't load `~/km/CLAUDE.md` from a session in `~/work`, and any run can edit files in `~/km`, so rules there are data an agent could rewrite (T16). The KM repo gets a `README.md` for people only. | |
| K4 | How do concurrent sessions in one box share `~/km`? | **A.** One working tree, every write through `ame-km` under a file lock. **B.** A git worktree of `~/km` for each session. | **A.** Runs write disjoint paths, so a lock and a rebase are enough. B leaves worktrees behind when sessions die without `SessionEnd` (spike S5). | |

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

### Identity option

`kmRepo` stays as it is. Its meaning widens:

| `kmRepo` | Box behaviour |
|---|---|
| A URL | As today: clone to `~/km` with the App token, retry until it works. `ame-km` pushes |
| `null` (default) | Local KM: copy `km/template/` from the image to `~/km`, `git init`, commit once as the box user. `ame-km` commits and never pushes |

If K1 is C, a `km.mode` enum replaces this table.

### Write ownership

| Path | Who writes it | How |
|---|---|---|
| `charters/<id>.md` | The charter generator writes it as `draft`. The owner sets `approved` and owns `goal` and `constraints` | Runs may only append to `decisions` and `open_questions`, through `ame-km charter-append` |
| `handoffs/<charter>/<seq>-<run-id>.*` | The run named in the file name | `ame-km write` |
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
  else AME_KM_REPO set
    loop until the clone works
      E->>G: git clone with App token
    end
  else no KM repo
    E->>K: km-init from the image template (mode local)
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
| K-T3 | An agent rewrites KM history to hide a change | The App token can force-push. A ruleset on the KM repo that blocks force pushes and deletion of `main` | Needs the ruleset. Is it available on a private repo on a free plan? Spike K-S2 |
| K-T4 | Local KM leaks data | It sits on the box's home volume, next to the raw transcripts, which are more sensitive. No new exposure | None new |
| K-T5 | A box with local KM loses its records when the home volume goes | Accepted for simple setups. `ame-km status` says "local, not backed up" | Expected |

## Assumptions and spikes

| # | Assumption | Spike |
|---|---|---|
| K-S1 | Two sessions in one box writing `~/km` at once both succeed through `ame-km` | Run two writers in a loop in a test box for a minute. Both sets of commits land, none lost |
| K-S2 | A ruleset can block force pushes and deletion on `main` of a private repo on user-a's plan, without blocking the App's normal pushes | Try it on the KM repo before the seed push |

## Error Handling

| Failure | Handling |
|---|---|
| Push fails three times | Commit stays local, listed in `ame-km-unpushed`. The next `SessionStart` says so and retries |
| `~/km` exists but isn't a git repo, or has local changes nobody committed | `ame-km` refuses to write, and `status` names the problem. A person fixes it. Nothing deletes `~/km` |
| An identity moves from local to git KM | The entrypoint sees `~/km` already exists and leaves it. `ame-km status` reports "local KM, but a KM repo is set". The person runs `ame-km adopt`, which adds the remote and pushes if the remote is empty, and refuses otherwise |
| The template changes `format` | `ame-km` refuses to write to a repo with a newer `format` than it knows. Older ones it writes as before. Migrations are their own PR |

## Definition of done

- [ ] The owner decides K1 to K4.
- [ ] Spikes K-S1 and K-S2 have results.
- [ ] An `ame` PR adds `km/template/`, `ame-km`, `km-init`, the `km` skill, the `SessionStart` hook and local mode, with a VM test for each mode.
- [ ] User-a's KM repo has its seed commit, and `~/km` in `box-user-a` pulls it.
- [ ] A staging box with no `kmRepo` starts with a local `~/km`, and `ame-km write` works in it.
- [ ] DDD-0002's feature 2 (run capture) writes through `ame-km`.
