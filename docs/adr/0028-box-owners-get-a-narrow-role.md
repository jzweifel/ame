# ADR-0028: Box owners get a narrow role, not admin

- Status: Accepted (owner, 2026-12-14)
- Date: 2026-12-14

In the context of each identity's OIDC user being bound to the built-in `admin` role in its box namespace, facing the M0 review finding that `admin` (and `edit`) can add a NetworkPolicy that re-opens the box's egress, we decided for a custom `ame-box-owner` ClusterRole that allows reading the namespace, exec, attach, logs, port-forward and deleting pods, and refuses writes to NetworkPolicies, Roles, RoleBindings, ServiceAccounts and Secrets, and against keeping `admin` with an admission policy that blocks those writes, to achieve namespace access that is enough to work in a box but can't undo its isolation, accepting that the owner changes a box's policy or Secrets only through the deploy.
