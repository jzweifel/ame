# Use your box

Your box is `box-<login>`, where `<login>` is your GitHub login in lower case. It lives in the namespace `u-<login>` and keeps your home directory across restarts and updates. This guide covers the first sign-in and the three ways in: a browser or phone, a terminal, and `kubectl`.

## First time: sign in

You do this once per box. Your sign-in stays on the home volume.

1. Open the box's tmux session, by ssh or by `kubectl` (see below).
2. In the first window, run `claude auth login` and follow the link. Use your own Claude account.
3. Switch to the `remote-control` window (`Ctrl-b n`). Answer the trust prompt for `~/work`. Remote Control then connects and waits.

Don't run `gh auth login`. If your operator set up the GitHub App, `gh` and `git` already use a short-lived token for your repos, and the box deletes any personal `gh` login when it starts.

## From a browser or phone

Open [claude.ai/code](https://claude.ai/code), or Claude Code in the Claude app, and pick `box-<login>`. Each new session gets its own git worktree under `~/work`, so sessions don't step on each other. Sessions keep running when you close the tab. Anthropic's [Remote Control docs](https://code.claude.com/docs/en/remote-control) cover the client side.

A Claude project thread can use the box the same way, so a project's threads can do their work in your box.

## From a terminal

On the homelab profile, the box is a node on your tailnet named `box-<login>`. Your operator adds your SSH public keys to your identity.

```bash
ssh <login>@box-<login>
tmux attach -t main
```

An SSH login opens a plain bash shell with the box's tools on `PATH`. `tmux attach -t main` reaches the session where Remote Control runs. Detach with `Ctrl-b d`.

IDE remote over SSH (VS Code, Zed, Cursor) uses the same host, but isn't tested yet.

## With kubectl

If your operator gave you an OIDC kubeconfig, you have the `ame-box-owner` role in your own namespace. You can read pods and logs, exec, attach, port-forward and delete your pod. You can't read Secrets or change network policy or RBAC.

```bash
kubectl -n u-<login> exec -it box-<login>-0 -c box -- \
  env TERM=xterm-256color tmux -S /tmp/tmux-1000/default attach -t main
```

To restart the box, delete the pod. The StatefulSet starts a new one with the same volumes:

```bash
kubectl -n u-<login> delete pod box-<login>-0
```

## What stays and what doesn't

| Survives a restart or update | Comes back from the stack on each start |
|---|---|
| Everything under your home: `~/work`, sign-ins, Claude Code history, trust answers | `/etc/claude-code` (company, org and team settings) |
| The Nix store on the nix volume | `~/.claude/settings.json`, `~/.claude/CLAUDE.md` and layer skills (edits last until the next restart) |
| | Packages on `PATH`, gitconfig, ssh config |

MCP servers you add yourself stay. To make a change permanent, put it in your personal layer: see [Customize your stack](customize-your-stack.md).

## Tips

- Commits get `AME-Run` and `AME-Stack` trailers from a hook in the box. The hook also puts the session's model in the co-author line, so `Claude Code` becomes, for example, `Claude Opus 5.5`. Leave them, they tie each change to the run and stack that made it.
- The box keeps knowledge in `~/km`: a clone of your knowledge repo, or a local repo that never pushes. Write to it with `ame-km`, not `git`. Your identity can turn it off with `km.mode = "off"`. Each session leaves a record in `~/km/runs/`, with secrets redacted.
- If Remote Control exits, its window restarts it after 10 seconds.
