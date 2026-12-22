# How we build AME

- Status: Living. Change this document in the same PR that changes the practice.
- Last reviewed: 2026-12-20, after the [M1 retrospective](retros/m1.md)

This document describes how the owner and Claude build AME today. It is a description of practice, not a rule set. When the practice changes, update this file.

## Roles

| Role | Who | Does |
|---|---|---|
| Owner | The human who owns AME | Sets goals, decides, reviews and merges every PR, marks homelab PRs ready, does steps that need a person (sign-ins, trust prompts, secrets). |
| Coordinator | A Claude in the AME Claude project chat | Keeps the plan, proposes the next step, starts one thread for each step, carries results back to the owner. It is the first supervisor (ADR-0025). |
| Thread | A Claude working on one step | Does the step, keeps a progress checklist, drafts a PR, replies with the result. |
| Box agent | Claude Code inside a box | Does a thread's work when the thread runs in a box. It cannot merge its own PR. |

## Where work runs

- **Remote Control on the owner's Mac.** Most M0 threads ran here, in the `ame` or homelab folder. A chat can use one Remote Control folder.
- **Remote Control in a box.** Since the end of M0, threads can run in `box-user-a` (owns this repo) or `box-user-b` (owns the homelab repo). Each box runs `claude remote-control` in `~/work`, which is a git repo so that worktree mode can start.
- **Builders.** x86_64-linux checks and VM tests run on a KVM builder VM. aarch64-linux builds run on a local Linux builder VM on the Mac, which someone must start first.
- **CI.** GitHub Actions runs the box and deploy VM tests on every pull request and on each push to main. A box reads the results with `gh api repos/jzweifel/ame/commits/<sha>/check-runs` instead of running the VM tests itself. To wait for them, it runs `gh pr checks <pr> --watch` in the background, not a sleep loop. It runs them locally only when asked.

## The milestone loop

1. **Decide.** Write or update decision records: ADRs for architecture, PDRs for product, an HLD for the platform, and a DDD for the milestone. Each DDD lists its environment assumptions and has a short threat model: how could a box abuse this? The owner accepts the records. See [docs/README.md](README.md). (Assumptions and threat model are new after M0.)
2. **Plan.** The coordinator turns the DDD into ordered steps, with the definition of done for the milestone.
3. **Review the design.** A separate thread reviews the DDD adversarially and adds what it finds to the threat model. The owner decides the open decisions. (New after M0.)
4. **Spike.** For each environment assumption in the DDD, a thread tests it in an hour or less. GitHub repo settings, Actions policies and App permissions count as environment assumptions. (New after M0, widened after M1.)
5. **Build.** One thread for each step. Each thread follows [the step lifecycle](#the-step-lifecycle).
6. **Review.** A separate thread does an end-to-end test against the definition of done, then an adversarial review. Fix the gaps it finds as new steps.
7. **Measure.** Measure the exit criteria over runs that started after every feature they measure was live, not over the build period. (New after M1.)
8. **Demo.** Show the milestone working on the demo target (Rancher Desktop).
9. **Retro.** Write `docs/retros/<milestone>.md` and update this document.

## The step lifecycle

1. The coordinator starts a thread with the step's scope and links to the records. For work in a box, the step has a charter in KM, and the owner sets its `status: approved` before the thread starts. (New after M1.)
2. The thread posts a progress checklist.
3. The thread does the work in a branch or worktree and runs the checks. A box agent deploys to ame-stg and runs the smoke test before it opens a PR.
4. The thread pushes and opens a draft PR. The PR body says what changed, how the thread tested it and what it skipped. A PR from a box has a `Run record: runs/<AME-Run>.md` line, written when the PR opens. The record fills in when the session stops. (New after M1.)
5. A box session runs `/handoff` when its PR is open and before it starts the next PR, so each PR has its own run and the owner logs a verdict. (New after M1.)
6. The thread replies to the owner with the PR link.
7. The owner reviews. If there are comments, the thread fixes them in the same PR.
8. The owner marks the PR ready if needed, adds `/review-time <minutes>` in a comment or in the approval, and merges it. (Review time is new after M1.)
9. The thread ticks the matching item in the milestone's definition of done, in the same PR or the next one. (New after M1.)
10. The coordinator records lasting facts in project memory and proposes the next step.

If a step needs both repos, the thread opens a PR in each. The homelab PR bumps the `ame` input after the `ame` PR merges.

## Conventions

- **Small PRs, one purpose each.** When several steps depend on each other, stack them or combine them, so the owner merges once.
- **Public names.** This repo is public. Docs use placeholders such as the owner, user-a, user-b, `<homelab-repo>` and the OIDC provider. Real names stay out of the repo.
- **Code comments stand on their own.** Code and option descriptions never cite ADR, PDR or DDD numbers. Docs and PR text may cite them.
- **Commit trailers.** Commits made in a box carry `AME-Run`, `AME-Stack` and a co-author trailer that names the model. The box's commit hook writes all three.
- **Clear writing.** Short sentences, active voice, no hard-wrapped Markdown.
- **Formatting.** nixfmt from the pinned nixpkgs at default width.
- **Nix on this repo.** The repo uses SHA-256 git objects. Use `path:.` for local flake commands.

## Guards

- A box agent cannot merge its own PR. A box-side hook blocks it.
- A box agent cannot stage files in bulk. A box-side hook refuses `git add -A`, `--all`, `.` and `:/`, so agents stage files by name.
- Claude does not mark homelab PRs ready. The owner does.
- Agents never deploy their own floor (ADR-0023). The owner deploys ame0 from the homelab repo.
- Changes to `ame-host` or the box image deploy to ame-stg before ame0, also when a thread on the Mac makes them. (New after M1.)
- Steps that cannot be undone, such as a production change, wait for the owner's yes.

## Memory and records

- **Decision records** in `docs/` hold decisions and designs. They are the canonical copy.
- **Project memory** holds operational facts a later thread would otherwise rediscover: addresses, workarounds, who owns what. Each thread saves facts in the turn it learns them.
- **Retros** in `docs/retros/` hold what we learned at the end of each milestone.

## Known friction

These are open costs of the current process. Remove an item when it no longer applies.

- Remote Control asks the owner to trust each new folder.
- One Remote Control folder for each chat, so work across both repos needs extra threads.
- Each PR waits for the owner, so threads sit idle when the owner is away.
- The AME GitHub App can't push workflow files, so the owner commits `.github/workflows` changes by hand, and those commits carry no run trailers.
- Box auto mode runs staging deploys and VM tests only on the owner's own words in the thread, so each needs a round trip.
- ame0 lags `main` until the owner bumps the homelab input and deploys.
- The exit measurement is manual until a `metrics` command exists.

## Changelog

| Date | Change |
|---|---|
| 2026-12-20 | After the [M1 retrospective](retros/m1.md): approved charters before box runs, the run record link at PR open, `/handoff` per PR, review time on merge, ticking the definition of done, staging before ame0 for seed changes, a measure step, and GitHub defaults as spike targets. Drops the code-owner friction item, which the App fixed. |
| 2026-12-14 | Adds the design review step, first used for M1. |
| 2026-12-14 | First version, written from M0 practice. Adds the spike and threat-model steps from the M0 retro. |
