# ADR-0018: Run the M0 host as a NixOS VM, not an LXC

- Status: Accepted
- Date: 2026-12-09

In the context of adding ame0 to a hypervisor fleet of NixOS LXCs and VMs, facing k3s's need for cgroup and kernel-module access that unprivileged LXCs make painful, we decided for a NixOS VM (4+ vCPU, 16+ GB RAM) running `services.k3s` as a single server node and against an LXC, to achieve a host that one `nixos-rebuild` brings up with the cluster, accepting a VM's extra overhead.
