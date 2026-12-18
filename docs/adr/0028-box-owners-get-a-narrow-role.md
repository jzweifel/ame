# ADR-0028: Box owners get a narrow role, not admin

- Status: Accepted (owner, 2026-12-14)
- Date: 2026-12-14

In the context of each identity's OIDC user being bound to the built-in `admin` role in its box namespace, facing the M0 review finding that `admin` (and `edit`) can add a NetworkPolicy that re-opens the box's egress, we decided for a custom `ame-box-owner` ClusterRole that allows reading the namespace, exec, attach, logs, port-forward and deleting pods, and refuses writes to NetworkPolicies, Roles, RoleBindings, ServiceAccounts and Secrets, and against keeping `admin` with an admission policy that blocks those writes, to achieve namespace access that is enough to work in a box but can't undo its isolation, accepting that the owner changes a box's policy or Secrets only through the deploy.

## Note (2026-12-14): no Secret reads

The [M1 design review](../reviews/m1-design.md) proposes that "reading the namespace" excludes Secrets: the role has no `get`, `list` or `watch` on them. Exec can reach every container of a box pod, so no container of a box pod may hold a key that outlives the pod's own tokens. Spike S7 tests both.

## Note (2026-12-18): exec reaches only the box container

RBAC can't name a container, so `pods/exec` and `pods/attach` reached every container of the box pod, the Tailscale sidecar too. From the sidecar, the owner, or anyone with a stolen kubeconfig, could use tailscaled to reach the tailnet and its subnet routes, which the NetworkPolicy doesn't filter (T17 in DDD-0002). A ValidatingAdmissionPolicy in the bundle now refuses exec and attach in box namespaces unless the request names the `box` container. cluster-admin (`system:masters`) is exempt, for the deploy and for debugging. Port-forward stays allowed: it reaches the pod's network namespace, which is the box's own. A [spike](../reviews/m1-exec-limit-spike.md) on a throwaway k3s at the version ame0 runs showed that it works, and the deploy VM test checks it against the real box pods.
