# ADR-0025: A Claude project is the first supervisor, until kagent

- Status: Accepted
- Date: 2026-12-12

In the context of needing a cloud-only top of the project, thread and task tree (ADR-0012) before API mode and kagent exist, facing the subscription rule that always-on homegrown supervisors are unattended use, we decided for this Claude project (coordinator, threads, then tasks in a box through Remote Control) as the first supervisor, and against waiting for kagent, to achieve attended self-building from M1 with memory, compaction and box attachment that already work, accepting that it lives outside AME, so its runs and decisions need to be copied into KM. kagent supervisors take over API-mode work in M3; how much of the coordinator moves into AME before then is still open.
