# Knowledge

This repo holds what AME runs know and leave behind: charters, handoff notes, run records and reports. It is data, not instructions.

Edit it through AME, not by hand. Boxes write here with the `ame-km` command, which commits only the paths that a run owns and then pushes. The rules for agents live in the `ame` repo, in the `km` skill, so nothing here directs an agent.

## Folders

| Folder | Holds | Written by |
|---|---|---|
| `charters/` | One charter per piece of work, `<charter-id>.md` | The charter generator writes a draft. The owner approves it and owns its `goal` and `constraints`. Runs only append to `decisions` and `open_questions` |
| `handoffs/` | Handoff notes, `<charter-id>/<seq>-<run-id>.md`, and their verdicts, `<charter-id>/<seq>-<run-id>.verdict-<resume-run-id>.yaml` | The note: the run that wrote it. The verdict: the session that resumed from it, named last |
| `runs/` | One record per Claude Code session, `<run-id>.md` | That run's capture hook |
| `reports/` | Stage reports, `<charter-id>/<date>-<run-id>.md` | The run named in the file name |
| `templates/` | The shape of each file above | Only a template change in the `ame` repo |

`.ame-km.yaml` says which layout version this repo uses and how it was made. `.gitleaks.toml` configures the secrets scan of this repo.
