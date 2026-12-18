# Try AME on a laptop

This guide runs two fake boxes, `user-a` and `user-b`, on Rancher Desktop. It needs no tailnet, no identity provider and no secrets. You can sign in to Claude Code in a box and drive it from claude.ai/code. Plan on about 15 minutes, most of it the first image build.

## What you need

- [Rancher Desktop](https://rancherdesktop.io/). It needs no admin access.
- [Nix](https://nixos.org/download/) with flakes turned on.
- On a Mac, a Linux builder for Nix, because the box image is Linux only. On Apple Silicon it must build `aarch64-linux`. With nix-darwin, set `nix.linux-builder.enable = true`. Without it, see nixpkgs' `darwin.linux-builder`.
- A Claude plan that includes Claude Code, if you want to sign in inside a box.

## Steps

1. Clone the repo:

   ```bash
   git clone https://github.com/jzweifel/ame && cd ame
   ```

2. Start Rancher Desktop with containerd and Kubernetes:

   ```bash
   rdctl start --container-engine.name containerd --kubernetes.enabled --application.admin-access=false
   ```

3. Put `~/.rd/bin` on your `PATH`, so the deploy finds `nerdctl`.

4. Deploy. This builds the box image, loads it with `nerdctl`, applies the bundle to the `rancher-desktop` context, and waits for both boxes:

   ```bash
   nix run path:.#deploy
   ```

5. Check the boxes:

   ```bash
   kubectl --context rancher-desktop get pods -A -l app.kubernetes.io/name=ame-box
   ```

6. Attach to `user-a`'s tmux session. Press `Ctrl-b d` to detach:

   ```bash
   kubectl --context rancher-desktop exec -it -n u-user-a box-user-a-0 -c box -- \
     tmux -S /tmp/tmux-1000/default attach -t main
   ```

7. In the first window, sign in: `claude auth login`. Follow the link it prints.

8. Switch to the `remote-control` window (`Ctrl-b n`). Answer the trust prompt for `~/work` once. The box now shows up as `box-user-a` in [claude.ai/code](https://claude.ai/code) and in the Claude app. Start a session there and ask it to do something in the box.

## What to look at

- `/etc/claude-code/` holds the settings from the company and team layers in [examples/demo/layers](../../examples/demo/layers). The box user can't change them.
- `~/.claude/` holds the personal layer, which the user can change.
- Each Remote Control session gets its own git worktree under `~/work`.
- Delete the pod and watch it come back with your sign-in and files intact: `kubectl --context rancher-desktop delete pod -n u-user-a box-user-a-0`.
- Change a layer in `examples/demo/layers`, run the deploy again, and the boxes roll to a new image.

## Clean up

```bash
kubectl --context rancher-desktop delete namespace u-user-a u-user-b
```

Deleting the namespaces also deletes the home volumes, so the next deploy starts fresh.

## Next

- [Use your box](use-your-box.md) for day-to-day use.
- [Customize your stack](customize-your-stack.md) to change what boxes get.
- [Run your own AME](run-your-own.md) for a real host.
