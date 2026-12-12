# ADR-0021: Claude project threads reach boxes through Remote Control server mode

- Status: Accepted
- Date: 2026-12-09

In the context of wanting Claude project threads to run in AME boxes on a personal plan, facing self-hosted environments being Team and Enterprise only, we decided for `claude remote-control --spawn worktree --name box-<login>` running supervised in each box's tmux, and against waiting for self-hosted environments, to achieve project threads that commit to per-session worktrees in M0, accepting that both boxes share one claude.ai account (the box, not the account, carries the identity) and that the server must be restarted after about 10 minutes offline.
