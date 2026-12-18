# Spike K-S1: two writers in one `~/km`

- Date: 2026-12-18
- Design: [DDD-0003](../design/ddd-0003-km-seed-and-km-optional-boxes.md), assumption K-S1
- Result: **Pass**, after one fix to `ame-km`

## Question

Two sessions in one box write `~/km` at the same time through `ame-km`. Do both sets of commits land, with none lost?

## Method

[`k-s1-km-writers.sh`](k-s1-km-writers.sh) uses the real `ame-km` and `km-init` from this repo. It makes a bare repo as the remote, seeds it with `km-init --remote`, and clones it. Two writers, with different run ids, each call `ame-km write handoffs/k-s1/<n>-<run-id>.md` in a loop for 60 seconds. Each write is a new file, so each write is one commit. At the end the script runs `ame-km sync` once in each clone, as the next `SessionStart` hook would. Then it counts the files and the `AME-Run` trailers on the remote, and the merge commits.

It ran on an x86_64 box, with the remote on local disk. That makes pushes far faster than GitHub, so contention is much higher than in real use.

```bash
nix build --no-link --print-out-paths path:.#ame-km path:.#km-init
PATH=<ame-km>/bin:<km-init>/bin:$PATH docs/spikes/k-s1-km-writers.sh <scratch> 60 shared
PATH=<ame-km>/bin:<km-init>/bin:$PATH docs/spikes/k-s1-km-writers.sh <scratch> 60 two-clones
```

## Results

| Layout | Writer | Attempted | Exit 0 | Exit 4 (committed, not pushed) | Other failures | On the remote |
|---|---|---|---|---|---|---|
| One clone, as in a box (first run) | a | 91 | 87 | 0 | 4 | 87 |
| | b | 91 | 87 | 0 | 4 | 87 |
| One clone, as in a box (after the fix) | a | 135 | 135 | 0 | 0 | 135 |
| | b | 135 | 135 | 0 | 0 | 135 |
| Two clones, as in two boxes (after the fix) | a | 184 | 182 | 2 | 0 | 184 |
| | b | 103 | 95 | 8 | 0 | 103 |

After the fix, every write reached the remote in both layouts. No commit was lost, and the history on the remote had no merge commits. Both clones ended clean, with an empty unpushed list.

## What we found

- **A race in the first version.** `ame-km write` checked for uncommitted changes before it took the lock. Another writer's new file sits uncommitted in the tree for a moment, so the check sometimes saw a dirty tree and refused. 8 of 182 writes failed this way, with exit 1. Nothing was lost or corrupted, because the refused writes never touched the tree. The fix: `ame-km` checks the repo only while it holds the lock. `status` also waits for the lock, for up to 10 seconds, for the same reason.
- **Two boxes on one remote push in turn.** With two clones, a push is often rejected because the other box pushed first. `ame-km` fetches, rebases and tries again, three times with backoff. Under this artificial load, 10 of 287 writes ran out of tries and exited 4. Their commits stayed local, were listed in `ame-km-unpushed`, and reached the remote on the next `ame-km sync`. This is the designed behaviour. In real use, with seconds between writes and GitHub's latency, it should be rare.
- **Git's push output was noisy.** Each rejected try printed git's hints. `ame-km` now logs each try and prints only the last failed try's output.

## Not covered

- Real GitHub, with the App token. The box's real `~/km` is the live KM repo, so the spike stayed off it.
- A writer killed while it holds the lock. `flock` releases the lock when the process dies, but a killed writer can leave its file uncommitted. `ame-km` then refuses to write, and `status` names the problem, as the design asks.
