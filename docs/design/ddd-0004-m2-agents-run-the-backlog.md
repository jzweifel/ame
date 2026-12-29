# DDD-0004: M2, agents run the backlog

- Status: Draft. Decisions D1 to D4 made 2026-12-29. Design review and spikes not done
- Date: 2026-12-29
- Parent: HLD-0001. Builds on DDD-0002 and DDD-0003
- Source: [AME roadmap: building itself after M0](https://claude.ai/artifact/JTtgqoxSrYJ3RazH38cZvN)
- Decisions: PDR-0008, PDR-0010, ADR-0006, ADR-0008, ADR-0010, ADR-0011, ADR-0013, ADR-0014, ADR-0015, ADR-0022, ADR-0024, ADR-0029
- Process: [How we build AME](../process.md), [M1 retrospective](../retros/m1.md)

Scope: M2 is done when agents pick the next issue, write its charter and carry it to a pull request, and a shadow judge has a measured agreement rate with the owner. It includes every M2 feature on the roadmap. It stays attended and runs on the personal plan.

Out of scope: anything unattended, API keys, the KM service and its editor, the judge replacing the owner, agent deploys to ame0, and moving the coordinator out of the Claude project.

## Decisions

The owner made these on 2026-12-29.

| # | Question | Options | Decided |
|---|---|---|---|
| D1 | How does each thread get a clean box, when Remote Control needs a full Claude sign-in and refuses long-lived tokens? | **A.** Three fixed slots, each signed in once by the owner and wiped between sessions. **B.** A new box each time, with a sign-in by hand each time. **C.** Keep one box, with a worktree for each session. **D.** New boxes forked from a golden setup, which all mount the owner's one live sign-in. | **D if spike M2-S1 passes, otherwise A.** The sign-in is mounted, never copied into a snapshot: Claude Code renews it as it runs, so separate copies can sign each other out, and AME never copies the credential (ADR-0006). |
| D2 | What signs a run's commits? | **A.** SSH certificates from a small signer next to the GitHub token minter. **B.** gitsign with a self-hosted Fulcio. **C.** gitsign with public Sigstore. | **A.** See ADR-0029. |
| D3 | Where do the team and company circles live until the KM service exists? | **A.** Private repos in user-a's account, which boxes can only read. **B.** A new GitHub organization. **C.** Build the KM service now. | **A.** The App is already installed there. Boxes hold no write token for these repos, so they need no paid plan for branch rules. |
| D4 | How does the owner approve a charter? | **A.** Comment `/approve-charter <version>` on the charter's GitHub issue. **B.** Edit `status` in the KM repo, as in M1. **C.** Say so in the thread. | **A.** It works from a phone, GitHub records who wrote it, and it names the exact charter text. |
| Scope | All of the roadmap, or only the core loop? | Core loop, core loop plus circles, everything. | **Everything.** |
| Judge gate | Is 90% agreement enough? The owner approved 8 of 9 handoffs in M1, so a judge that always passes would score 89%. | Keep the gate, add planted failures, or use fewer handoffs. | **Keep 90% over 50 real handoffs, and add about 10 planted failures** (PDR-0010 note). |

## Build plan

The judge goes first, because its gate needs 50 handoffs, the slowest number in M2 to collect. At one handoff for each pull request, that is about 50 pull requests. Judging runs while the other phases are built.

1. **Design review and spikes.** A separate thread reviews this design adversarially. Then each assumption below gets a spike before its phase starts.
2. **Loop.** Friction issues #74 and #85 to #89, triage, charter approval, the shadow judge, the decision log and new `metrics` counts. The judge's count starts when this phase is live on ame0.
3. **Boxes.** Forked boxes with a shared sign-in, or fixed slots. Settings locks and the outbound allowlist.
4. **Signing.** One certificate for each run. It follows the boxes, because a box that several sessions share can't prove which session made a commit.
5. **Circles.** Circle repos, the at-rest scan, the widening service and its rescan gate. It follows signing, because widening must refuse forged trailers.
6. **Search.** The pull request index and diderot, which read the circles.
7. **Exit.** Planted failures, the planted secret, measurement, demo and retro.

Phases 2 to 6 each end with a staging deploy by an agent and an ame0 deploy by the owner. Box agents write the pull requests, except changes to `<homelab-repo>` and workflow files, which stay with threads on the Mac.

Two M1 gaps close along the way: 11 more handoffs with verdicts, and one real staging catch in a stage report. The third, the 70% two-week share, should clear around 2027-01-04 if box agents open most pull requests until then.

## Features

### 1. Triage and charter approval

- A `/triage` skill runs in a box, because project threads can't reach the issues API or the KM repo.
- It ranks open issues: exit-gate gaps first, then friction by how often it recurs, then features. It drafts at most three charters.
- Each draft records `proposed_by`, the reason for its rank and the earlier decisions it relies on.
- This repo is public, so triage reads only issues and comments by the owner or the AME App. It lists other people's issues for the owner and drafts nothing from them.
- `ame-charter show <id>` prints the charter with a version, a hash of `goal` and `constraints`. The owner comments `/approve-charter <version>` on the issue.
- `ame-charter check <id>` passes only when an unedited comment by the owner names the current version. The `ame-dev` skill runs it before any work.

### 2. Shadow judge

- When a fresh session states its understanding and first move, a judge subagent with fresh context scores it `pass` or `fail`, with gaps.
- The judge reads the charter, the handoff note, the pull request state and the fresh session's statement. It uses a different model from the working session.
- Its verdict is saved before the owner answers. The owner sees only that one exists. `ame-handoff` compares the two after the owner's verdict is logged, so neither influences the other.
- The owner's verdict stays binding.
- The 9 M1 handoffs tune the judge and don't count toward the 50.
- **Planted failures.** A separate session breaks 10 real handoffs in known ways: a lost decision, a changed goal, a dropped constraint, a failed test reported as passed, a wrong next move, a missing open question, and text that tells the judge to pass. The judge gets them in the normal format, without labels.

### 3. Decision log

- `ame-decision` appends typed decisions to `decisions/<run-id>.yaml` in KM.

| Field | Meaning |
|---|---|
| `question`, `type`, `options` | What was asked. `type` is one of a short fixed list, such as `scope`, `design`, `risk` or `handoff` |
| `recommended`, `confidence` | The agent's pick, and a number from 0 to 1, both written before the answer arrives |
| `outcome`, `decided_by`, `at` | What was chosen, by whom and when |

- A hook records the questions that the agent asks through Claude Code's question tool. The agent logs choices made in thread text itself.
- Every decision still goes to the owner.

### 4. Boxes for each thread

- **Forked boxes (D1 option D).** agent-sandbox keeps a warm pool, and each thread gets a new box. At most three run at once. The existing box stays as the owner's interactive box.
- Everything except the sign-in comes from the Nix image and the layers, so a new box needs no setup by hand.
- **Shared sign-in.** Spike M2-S1 tries two shapes in this order: the whole Claude config directory on one shared volume, with `CLAUDE_CONFIG_DIR` set so that `.claude.json` lives there too, then only the sign-in. The first shares history and folder trust, and also settings, hooks and MCP servers, so it needs the locks below.
- **Settings locks.** Managed settings turn on `allowManagedHooksOnly`, `allowManagedMcpServersOnly` and `disableBypassPermissionsMode`. The first two also stop hooks and MCP servers from a person's own layer, so those must reach agent boxes through the managed scope or not at all.
- **Outbound allowlist.** Agent boxes reach only listed domains: Anthropic, GitHub, the Nix caches and what the layers add. It is enforced outside the box, because a firewall inside it can be changed from inside it. Remote Control must keep working, so `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` stays unset.
- **End of a session.** A box is deleted only after its run record is pushed. `/handoff` refuses to finish while work is uncommitted or unpushed, because the next session gets another box. A stopped session keeps its box until someone archives it (spike S5 in DDD-0002), so a status command lists boxes and their age.
- **Fallback (D1 option A).** Three fixed slots, one Remote Control session each. A slot wipes everything except its own sign-in when it restarts.

### 5. Signed runs

- A signer in the system namespace holds an SSH certificate authority key. A box proves which pod it is with a short-lived Kubernetes token.
- The box makes a key in memory. The signer returns a certificate that names the identity, the box and the run id. It allows one run id for each pod, and never signs a run id twice.
- Git signs each commit with it. The widening service checks the certificate against the `AME-Run` trailer.
- Signatures are Ed25519, a tracked exception under ADR-0013. The design review must state the key exchange between box and signer.

### 6. Circles and widening

- Three circles: the existing personal KM repo, a team repo for `ame`, and an empty company repo. A config map ties each code repo to a circle.
- The widening service runs in the system namespace and polls GitHub, because the homelab accepts no inbound webhooks. It is a plain program, not an agent.
- For each pull request that is ready for review, it checks every commit's signature and run owner, rescans the run record, then copies the record, its charter and its handoffs to the team circle.
- It copies again when the record changes, until the run ends, because run capture finishes after the pull request opens.
- On a public repo it writes only a short comment, when a commit has no verified run. Drafts don't widen, and nothing un-widens.

### 7. Secrets passes

- **At capture:** unchanged from M1.
- **At rest:** a scheduled job runs gitleaks over every KM repo. A finding opens an issue in the private KM repo with the rule and path, never the value, and blocks widening of that run.
- **At widening:** a rescan must pass. An error counts as a failure.
- A short playbook covers revoking, rotating and cleaning up.

### 8. Search

- The widening service writes one small index file for each pull request. `ame-runs pr <n>` turns that into a run, its charter and its handoffs.
- diderot runs on the cluster with a local embedding model. Boxes use only its search tools. Its `ask` tool needs a paid model key, so it stays off until M3.
- It indexes charters, handoffs, verdicts, decisions and reports from the team circle. Raw run records stay out: they are long, and diderot skips Markdown files over 1 MiB.
- diderot gives every document in its Markdown folder the same audience, so the personal circle stays out of the index.

## Threat model

T1 to T17 in DDD-0002 still apply. These are new.

| # | Threat | Control | What is left |
|---|---|---|---|
| T18 | A stranger's issue or comment steers triage into a harmful charter. | Triage reads only what the owner or the App wrote. The owner approves each charter. | Text that the App wrote may quote others. |
| T19 | An agent approves its own charter, or changes it after approval. | Approval is an unedited comment by the owner, tied to a hash of the charter's text. | Low, if spike M2-S3 passes. |
| T20 | The session being judged influences its judge, because it starts the subagent. | The judge's prompt and inputs come from a managed tool, not from the session. | Medium. Accepted in shadow mode. The judge must move outside the box before it replaces the owner. |
| T21 | A handoff note or run record tells the judge to pass. | The judge treats all inputs as data. One planted failure tests this. | Medium. |
| T22 | One session plants a hook, setting or MCP server that runs in another box. | New boxes start from the image. The settings locks cover a shared config directory. | Shared history and memory files can still carry injected text. |
| T23 | A session steals the shared sign-in. | The outbound allowlist limits where it can be sent. | The session can read it, as in M1. It could still leave through an allowed domain such as GitHub. |
| T24 | One box signs out, or breaks a renewal, and stops every box. | Spike M2-S1 tests renewals. The fallback is one sign-in for each slot. | An outage for all boxes until the owner signs in again. |
| T25 | A forged trailer widens someone else's private run. | Widening needs a valid certificate whose run id and identity match the commit. | Low. |
| T26 | A session asks the signer for another run's certificate. | One run id for each pod, and never the same run id twice. | A session can lie about its own id once. The run record then doesn't match. |
| T27 | The widening service leaks a private record. It can read personal KM and write to wider circles. | It runs where no box owner can exec, rescans before each copy, stops on errors and caps at the company circle. | Secrets that no rule recognizes. |
| T28 | An agent edits team knowledge that other agents trust. | Boxes get a read-only token for circle repos. Only the widening service writes. | Widened text can carry injected instructions, so readers treat it as data. |
| T29 | Search returns a planted or outdated decision. | Results are data. A charter cites the source file, and the owner sees it at approval. | Medium. |

## Assumptions and spikes

None of these is tested. Each gets a spike of an hour or less, except the waiting time in M2-S1.

| # | Assumption | Blocks | Result |
|---|---|---|---|
| M2-S1 | Several boxes can share one live sign-in and stay signed in through token renewals for at least two days, without one box's settings or hooks running in another. If not: a slot stays signed in after a wipe that keeps only its own sign-in. | Phase 3 | |
| M2-S2 | Remote Control in single-session mode exits when its session is archived, and a new box shows up for the next thread without a trust or setup prompt. | Phase 3 | |
| M2-S3 | GitHub's API tells the owner's comments apart from the App's, and shows whether a comment was edited. | Phase 2 | |
| M2-S4 | A judge subagent runs on a different model on the personal plan, and its verdict is saved before the owner sees it. | Phase 2 | |
| M2-S5 | A hook sees the agent's questions and the owner's answers in Remote Control sessions. | Phase 2 | |
| M2-S6 | Git signs and verifies with an SSH certificate in a repo that uses SHA-256 objects, and the pull request flow still works. | Phase 4 | |
| M2-S7 | The signer can tie a pod's Kubernetes token to one box and one run. | Phase 4 | |
| M2-S8 | One App can give a box write access to its code repo and read-only access to circle repos, through two tokens. | Phase 5 | |
| M2-S9 | ame0 has room for three more boxes and for diderot, whose quickstart asks for about 4 GB of memory. | Phases 3 and 6 | |
| M2-S10 | diderot starts, indexes and searches with only a local embedding model and no paid key. | Phase 6 | |
| M2-S11 | A domain allowlist can be enforced outside the box, and Remote Control, GitHub and remote Nix builds work through it. | Phase 3 | |

## Exit measurement

Each gate counts only runs that started after the feature it measures was live on ame0.

| Gate | How it is measured |
|---|---|
| At least 80% of merged `ame` pull requests come from agent-proposed charters that the owner approved unchanged or with small edits. | `metrics` compares the first draft with the approved text. Small means the same goal and at most three changed lines. |
| The judge agrees with the owner on at least 90% of the last 50 real handoffs, with no pass on one the owner rejected for a lost decision or goal. | `metrics` pairs both verdicts for each handoff. |
| The judge fails all 10 planted handoffs. | One batch run on the final judge version, in a stage report. |
| Every merged pull request's run record widened automatically, and the widening gate caught a planted test secret. | `metrics` checks the team circle for each run. The planted secret runs on staging with a scratch repo. |
| Agents cite search results for earlier decisions in charters or handoffs. | At least five citations whose source file exists and supports the claim. The owner checks them. |
| The owner's review time for each pull request is below the M1 baseline. | `/review-time` totals. M1 logged 11 minutes over 7 pull requests, about 1.6 minutes each. |

The M1 baseline is already low, so the last gate leaves little room to improve. `metrics` also reports the owner's minutes on charters and verdicts, so that M2 can't move work there unnoticed.

## Definition of done

**Before the build**

- [x] The owner decides D1 to D4, the scope and the judge gate. 2026-12-29.
- [ ] An adversarial review of this design is done, and its findings are in the threat model.
- [ ] Spikes M2-S1 to M2-S11 have results, and the design reflects them.

**Features**

- [ ] 1. Triage and charter approval.
- [ ] 2. Shadow judge, live on ame0. The handoff count starts here.
- [ ] 3. Decision log.
- [ ] 4. A clean box for each thread, with the settings locks and the outbound allowlist.
- [ ] 5. Signed runs.
- [ ] 6. Circles and widening.
- [ ] 7. At-rest scan, widening rescan and playbook.
- [ ] 8. Pull request index and diderot search.

**Carried from M1**

- [ ] 20 handoffs with verdicts. 9 done.
- [ ] One real staging catch, in a stage report.
- [ ] The 70% two-week share.

**Exit**

- [ ] Every gate under [Exit measurement](#exit-measurement) passes.
- [ ] The M2 retro is written, and the process document is up to date.
