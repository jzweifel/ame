# ADR-0007: Enforcement lives outside the box

- Status: Accepted
- Date: 2026-12-09

In the context of agents that can write to their own box, facing the fact that any config inside the box can be edited by a capable agent, we decided to enforce policy at the gateway, egress and identity layers, and against relying on in-box settings, to achieve controls an agent can't turn off, accepting that in-box config (managed settings, hooks) is only advisory. As a partial measure, boxes run as a non-root user with no sudo, and upper-layer files are root-owned in the image.
