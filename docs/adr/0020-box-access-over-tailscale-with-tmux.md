# ADR-0020: Box access over Tailscale, with tmux for drop-in

- Status: Accepted
- Date: 2026-12-09

In the context of humans needing to drop into any agent's session from a Mac or IDE, facing the cost of ingress, certificates and a custom remote server, we decided for the Tailscale Kubernetes operator exposing each box's sshd as `box-<login>`, with tmux inside the box and VS Code or Zed Remote SSH also working, and against ingress or rex in M0, to achieve one authenticated path with nothing exposed beyond the tailnet, accepting that rex is deferred until tmux falls short.

## Amendment (2026-12-13): a sidecar until headscale has the API

The owner's tailnet runs on headscale 0.29, not on Tailscale's own control server. The operator needs an OAuth client against the Tailscale API to make auth keys. headscale has merged that API for 0.30, which is not released yet. The owner chose not to run unreleased headscale, because it is the control server for the whole tailnet.

So in M0 each box pod runs a Tailscale sidecar instead of the operator. The sidecar runs the box image's Nix-pinned Tailscale in userspace mode, joins as `box-<login>`, and hands inbound connections to the box's sshd over the pod's loopback. A one-time pre-auth key comes from a Kubernetes Secret `tailscale-auth` that only the sidecar mounts, and the node key lives on its own volume. The box container sees neither. `lib.mkAme` takes `tailscaleLoginServer` for the control server's URL.

Revisit when headscale 0.30 ships: the operator then replaces the sidecar, and the tailnet names stay the same.
