# ADR-0020: Box access over Tailscale, with tmux for drop-in

- Status: Accepted
- Date: 2026-12-09

In the context of humans needing to drop into any agent's session from a Mac or IDE, facing the cost of ingress, certificates and a custom remote server, we decided for the Tailscale Kubernetes operator exposing each box's sshd as `box-<login>`, with tmux inside the box and VS Code or Zed Remote SSH also working, and against ingress or rex in M0, to achieve one authenticated path with nothing exposed beyond the tailnet, accepting that rex is deferred until tmux falls short.
