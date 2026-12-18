---
description: The consolidated state of one demand (or all of them), read from disk and from GitHub — never from the session's memory
argument-hint: "[TASK-XXX]"
---

# /faber-status

Argument (optional): **$ARGUMENTS**

Everything is read **now, from disk and from `gh`** — what is not there did not
happen.

**With no argument (overview):**
1. `git fetch -q origin @@FABER_TRUNK@@` and `faber/scripts/effective-state.sh --all`
   (one line per demand, with the **effective** state: `DERIVED=yes` = `pr-open`
   on the trunk, PR merged, `done`). For the ones not in `done`/`cancelled`, read
   `faber/tasks/TASK-*/state.yaml`: the type, the last entry in `history`, and the
   block (if any).
2. Highlight **@@FABER_OWNER_NAME@@'s queue** (batching, §20): demands stopped
   at a human gate — `ready-for-dev` awaiting G1, `my-review` awaiting G6,
   `pr-open` (the effective state, not derived) awaiting G8 — with each issue's
   link. A derived `done` whose issue is still open: point to
   `/faber-approve TASK-XXX G8` (`close-task.sh` closes it).
3. If `faber/bootstrap/CONTEXT.md` says `status: pending`, say that the
   factory's bootstrap has not been completed yet (`/faber-init`).

**With TASK-XXX:**
1. `state.yaml`: the effective state (`effective-state.sh TASK-XXX`), block, the
   last 3 transitions in `history`, the table of the 9 gates
   (status/approver/evidence), and `ui_impact`. In a derived `done`, G8/G9 stay
   `pending` in the file: their record is on the issue.
2. `faber/scripts/board.sh status <issue#>` (the real column plus labels; a
   no-op when `FABER_GH=off`).
3. `gh issue view <issue#> --comments` (the last 3 comments) — when `FABER_GH=on`.
4. The handoff with the highest numeric prefix in `handoffs/` (if there is one):
   its `suggested_next_action` and `open_issues`.
5. Any divergence between the projections (state × board × issue)? Point it out
   and suggest reconciling through `board.sh` — `state.yaml` is the source of
   truth (§6.1); a derived `done` with the issue closed and the board in `done` is
   not a divergence (§6.3).

Format: a short table plus at most 5 lines of prose stating the next action;
handoffs and logs go in by path, never pasted (CLAUDE.md §4).
