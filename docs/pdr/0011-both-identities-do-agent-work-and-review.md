# PDR-0011: Both identities do agent work and review

- Status: Accepted
- Date: 2026-12-12

In the context of two AME identities (user-a and user-b) and a self-building roadmap, facing the choice of splitting them into a fixed agent identity and a fixed reviewer, we decided (owner, 2026-12-12) that both do agent work and both review, and against a fixed split, to achieve flexibility in which box a thread starts on, accepting that "agent author is not the reviewer" must be checked per PR rather than guaranteed by identity.

## Amendment (2026-12-13): each identity owns a repo

The owner chose to split the identities by repository, not by role. user-a boxes work on the `ame` repo, and user-b boxes work on `<homelab-repo>`. When a change needs the other repo, one box asks a box of the other identity to make it. Each identity can have more than one box.

This keeps "both identities do agent work". It drops "start a thread on either box" and "both review". It also closes the cross-approval risk for these two repos: user-b has no write access to `ame`, so a user-b box can't approve an `ame` pull request, and the same holds the other way.

A box can still merge a pull request in its own repo, because each box's `gh` login owns that repo. The company layer adds a managed PreToolUse hook that refuses Bash commands that merge, approve or review a pull request, change branch protection or rulesets, or push to `main`. Users can't turn off a managed hook. The hook matches command text, so it is a guardrail, not enforcement. A token with no merge or review rights replaces it when AME has its own GitHub App.
