# ADR-0026: Boxes build and test through a remote Nix builder

- Status: Accepted
- Date: 2026-12-12

In the context of agents needing to run `nix flake check` and NixOS VM tests on their own changes, facing boxes being unprivileged pods with no KVM, we decided for a builder VM in the fleet reached through `nix.buildMachines` with a per-box SSH key, and against privileged or KVM-enabled box pods, to achieve full test coverage without weakening box isolation, accepting one more shared machine and a per-box key to manage.
