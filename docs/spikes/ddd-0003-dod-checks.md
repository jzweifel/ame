# DDD-0003 definition of done: staging checks

- Date: 2026-12-19
- Design: [DDD-0003](../design/ddd-0003-km-seed-and-km-optional-boxes.md), definition of done
- Charter: issue #54
- Result: **Check A passes. Check B passes for the helpers but not for `/handoff` itself.** The staging box without KM has no `/handoff` skill and no Claude login.

## Question

Do the two staging boxes behave as DDD-0003 says?

- Check A: stg-a has no `km.repo`. Does it start with a local `~/km`, and does `ame-km write` work in it?
- Check B: stg-b has `km.mode = "off"`. Does it have no `~/km`, and does `/handoff` print its note in the session?

## Method

The box deployed main to ame-stg first. Staging had been running a feature branch, so the checks would otherwise not test main.

```bash
AME_DEPLOY_REV=$(git rev-parse HEAD) nix run path:.#deploy-staging
```

The deploy used main at `5e0982e`. Both StatefulSets rolled, and both pods then reported `AME_REV=5e0982e…`. The image did not change.

Each check ran in the box container as the box user. `kubectl exec` lands as root, so the command drops to uid 1000 with `setpriv`, as the entrypoint does. It then copies the environment of the box's tmux server. That gives it the same `PATH`, `GIT_CONFIG_SYSTEM` and `AME_*` values as a session. Without that environment, `ame-km write` fails with "Author identity unknown", because git can't see the stack's gitconfig.

```bash
kubectl --context ame-stg -n u-<login> exec -c box box-<login>-0 -- \
  setpriv --reuid=1000 --regid=1000 --init-groups -- bash -c '
    for p in /proc/[0-9]*; do [[ $(tr "\0" " " < $p/cmdline) == tmux* ]] && { pid=${p#/proc/}; break; }; done
    mapfile -d "" envs < /proc/$pid/environ
    exec env -i "${envs[@]}" bash -c "$1"' _ '<check>'
```

No Claude session ran. Neither staging box has a Claude login. So `ame-km write` got `AME_RUN` by hand, which a session's `SessionStart` hook sets.

## Check A: stg-a, local `~/km`

```bash
ame-km status
git -C ~/km remote | wc -l
AME_RUN=dod-check-20261219 ame-km write reports/54-km-dod-wrapup/2026-12-19-dod-check-20261219.md \
  --message "DDD-0003 DoD check from a staging box" < note.md
git -C ~/km log -1 --format='%h %s%n%(trailers)'
git -C ~/km status --short
```

| Step | Result |
|---|---|
| `AME_KM_MODE` | `local` |
| `ame-km status` | Exit 0. `mode: local`, `note: local, not backed up`. |
| `~/km` | A git repo with no remotes. Its root commit is "Seed KM from the ame template", and `.ame-km.yaml` says `created.at: 2026-12-18T21:13:38Z`. The first start seeded it, and the volume kept it. |
| `ame-km write` | Exit 0. It made commit `e6d509e` with `AME-Run: dod-check-20261219` and the stack's `AME-Stack` trailer. The tree stayed clean. |

Two things showed up on the way. Neither is a fault in `ame-km`.

- `ame-km write` refuses without `AME_RUN` (exit 3). That is by design: it can't tell which run is writing.
- It refuses a path that does not hold the run id (exit 3). A report must be `reports/<dir>/<date>-<run>.md`. The `km` skill already says so.

**Pass.**

## Check B: stg-b, KM off

```bash
test -e ~/km
ame-km status; echo $?
echo "note body" | ame-handoff note 54-km-dod-wrapup; echo $?
find -L /etc/claude-code -name SKILL.md
claude -p "say ok"
```

| Step | Result |
|---|---|
| `AME_KM_MODE` | `off` |
| `~/km` | Absent. `~` holds only `.ame`, `.claude`, `.claude.json` and `.gitconfig`. |
| `ame-km status` | Exit 5, "KM is off". |
| `ame-handoff note` | Exit 5, "KM is off". It wrote nothing, and `~/km` stayed absent. |
| `/handoff` skill | **Absent.** `/etc/claude-code` holds only `CLAUDE.md` and `managed-settings.json`. stg-b has no team layer, and the handoff skill ships in the `ame` team layer. |
| Claude session | **Not possible.** `claude -p` answers "Not logged in". Staging boxes use subscription mode, and nobody has logged in on stg-b. |

The helpers take the exit 5 path that the skill's "When KM is off" section starts from. But `/handoff` can't print its note on stg-b, because stg-b has no `/handoff`. And no session can run there until a person logs in.

**Not passed.** The DoD box stays open.

## What would close check B

Two changes, and the owner should pick:

1. Give stg-b the `ame` team layer in `examples/staging`, so it gets the `km` and `handoff` skills. stg-b would then no longer test a box with only the company layer. The other choice is a new team layer that holds only the skills.
2. Log in Claude on stg-b once, then run `/handoff` in a session there and check that the note prints in a fenced block.

## Other DoD items

These were already true. This record ticks them with links.

- The three KM modes, `ame-km`, `km-init`, the template, the `km` skill and the hook: PR #33, merged 2026-12-18, and PR #34, merged 2026-12-18. PR #34 has a VM test for each mode.
- User-a's KM repo has its seed commit, `f62f9bf` "Seed KM from the ame template", made 2026-12-18. On 2026-12-19, `~/km` in user-a's box has that commit as its root, and `ame-km status` reports git mode and a fresh sync.
- Run capture writes through `ame-km`: PR #36, merged 2026-12-19. `lib/run-capture.nix` calls `ame-km write runs/<run>.md`. On stg-a, both run records are commits named "Record run <id>" with a matching `AME-Run` trailer.
