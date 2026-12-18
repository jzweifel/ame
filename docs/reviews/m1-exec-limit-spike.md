# Spike: limit exec and attach to the box container

- Date: 2026-12-18
- Scope: can a ValidatingAdmissionPolicy on `CONNECT` limit `pods/exec` and `pods/attach` to one container of a pod, for the box owner and not for cluster-admin? This closes T17 in [DDD-0002](../design/ddd-0002-m1-attended-self-building.md).
- Method: a throwaway single-node k3s in a NixOS VM test on the owner's builder, from this repo's nixpkgs pin. The server reported `v1.36.6+k3s1`, the same version as ame0. Nothing ran on ame0. The test made a labeled box namespace and an unlabeled one, each with a pod with two containers, `box` and `side`. It bound a role with `get` and `create` on `pods/exec` and `pods/attach` to `oidc:a`, in both namespaces. Then it applied the policy as it is in the bundle, with the namespace selector, the `system:masters` match condition and `has(object.container) && object.container == 'box'`. Each check ran as `--as oidc:a`, so the request had no `system:masters` group.

## Result: pass

| Request | Result |
|---|---|
| Owner: `exec -c box` | Allowed. |
| Owner: `exec -c side` | Refused: `ValidatingAdmissionPolicy ... denied request`, with the policy's message. |
| Owner: `exec` without `-c` | Allowed. kubectl picks the first container (`Defaulted container "box"`) and names it in the request. |
| Owner: `attach -c side` | Refused, with the same message. |
| Owner: `attach -c box` | Allowed. The session stayed open until the test's timeout. |
| Owner: `exec -c side` in the unlabeled namespace | Allowed. The policy acts only in box namespaces. |
| cluster-admin: `exec -c side` | Allowed. |
| Owner: raw `POST .../exec` with no `container` parameter | Refused with 422. `has(object.container)` is false when the parameter is missing. |
| Owner: raw `POST .../exec?container=box` | Passed admission, then got `400 Upgrade request required`, because the request had no upgrade. |

## Notes

- The API server runs CEL admission on `CONNECT` for these subresources. `object` is the `PodExecOptions` or `PodAttachOptions` from the request's query parameters.
- The policy needs no type check for the options objects. It worked within seconds of `kubectl apply`.
- A busy hypervisor slowed the first attempts. Test VMs timed out while booting, and the API server timed out on the first `apply`. The spike waits for `/readyz` before it applies.
