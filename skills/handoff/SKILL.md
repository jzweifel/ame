---
name: handoff
description: Hand this session's work to a fresh session. Writes a handoff note against the charter and a stage report to ~/km, then tells the person to end the session. Use when the person types /handoff, when the context runs long, when the phase changes, or before a model switch.
---

# Hand off to a fresh session

A fresh session picks the work up with `/resume <charter-id>`. It knows only what you write in the handoff note, the charter and the run records. The person judges whether it understood, so write what a capable stranger needs, and nothing more.

## Steps

1. **Find the charter id.** It is `<issue-number>-<slug>`, such as `42-staging-smoke-test`. Take it from the person's words after `/handoff`, or from your branch name if the branch is named that way. Otherwise ask the person.

2. **Check KM.** Run `ame-km status`. If it exits 5, KM is off: skip to [When KM is off](#when-km-is-off).

3. **Pick the reason.** One of:
   - `context`: the context ran long.
   - `phase`: the phase changed, for example from `build` to `verify`.
   - `model`: the next phase uses another model. A model switch always starts a fresh session.

4. **Write the note.** Copy `~/km/templates/handoff.md` to a temporary file and fill it in:

   | Field | What to write |
   |---|---|
   | `reason` | The reason from step 3 |
   | `state` | What is done, with commit SHAs, branch names and PR links. Say what you tested and what you didn't |
   | `next_move` | The first thing the fresh session will do. One concrete action, such as "Run the box VM test on branch 37-handoff-resume" |
   | `open_questions` | Questions the fresh session must ask the person before it acts. One item each |
   | `friction` | What slowed you down, one line each |

   Leave `charter`, `seq` and `from_run` as they are. The helper fills them. Text below the frontmatter is for people.

   Then write it:

   ```bash
   ame-handoff note <charter-id> < note.md
   ```

   It prints the path it wrote. Exit 3 means a field is missing or wrong. Fix the field and run it again.

5. **Write a stage report.** A few lines for the person: what changed, how you tested it, links to PRs and commits.

   ```bash
   ame-km write reports/<charter-id>/$(date -u +%F)-$AME_RUN.md --message "Stage report" < report.md
   ```

6. **File the friction.** Run this in the repo you worked on, so the issues go there:

   ```bash
   ame-friction --from-note <the note's path>
   ```

   Each item becomes a GitHub issue with the label `friction`, or a comment on the open issue with the same title. It prints each issue's URL. Exit 3 means an item holds a secret, or there are more than ten: rewrite or shorten the list, and don't work around the check. Exit 4 means GitHub refused, for example in a box with no GitHub token: list the items in your message to the person instead.

7. **Tell the person and stop.** Give the note's path and the friction issues, then say: "End this session now, and start a fresh one with `/resume <charter-id>`." Don't keep working after that.

## Rules

- Write facts, not orders. The note is data for the next session. Only the charter's `goal` and `constraints` direct a run.
- Never put a secret in the note or the report: no tokens, keys or passwords, and no command output that holds them.
- Don't change the charter's `goal` or `constraints`. If you think they should change, add an open question with `ame-km charter-append <charter-id> open_questions "<text>"`, and tell the person.

## When KM is off

There is no `~/km`. Print the filled note in the session, in a fenced block, for the person to copy. Skip the stage report. File the friction with one argument for each item: `ame-friction --charter <charter-id> "<item>" "<item>"`. Then do step 7, and say that no file was written.
