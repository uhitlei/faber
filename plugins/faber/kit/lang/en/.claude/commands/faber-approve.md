---
description: Records the Owner's approval of a human gate (G1/G6/G8) and unlocks the matching transition
argument-hint: TASK-XXX <G1|G6|G8>
---

# /faber-approve

Arguments: **$ARGUMENTS**

This command records **@@FABER_OWNER_NAME@@**'s decision — G1, G6 and G8 belong
to them alone (CLAUDE.md §1). The CTO **never** runs `/faber-approve` on its own
initiative; if this command was typed, the Owner is the one who approved.

1. Confirm in your reply which gate is being approved and for which demand;
   if the argument is ambiguous (no gate, or no TASK), ask.
2. **G1 and G6** — record it (mechanics by script, with `@@FABER_OWNER@@` as the author):
   `faber/scripts/gate-set.sh TASK-XXX <gate> approved --by @@FABER_OWNER@@ --evidence "approved by @@FABER_OWNER_NAME@@ via /faber-approve on <date>"`
   (H1 asks for confirmation on this command: confirming the dialog **is** the approval.)
3. Unlock the flow's transition (§5/§6.2):
   - **G1** → `faber/scripts/transition.sh TASK-XXX in-development`
   - **G6** → `faber/scripts/transition.sh TASK-XXX ready-for-pr`
   - **G8** (the Owner has already merged on GitHub) → **only** the closing, from
     the repository root (never from inside the worktree, which is removed):
     `faber/scripts/close-task.sh TASK-XXX`
     Do **not** run `gate-set.sh` or `transition.sh` at G8: the demand is already
     in derived `done` (`state.yaml` reached the trunk in `pr-open` through the
     PR) and nothing is committed after the merge. `close-task.sh` checks (with a
     fetch) that the branch's PR was merged into `@@FABER_TRUNK@@` and that the
     cleanup can run; then it runs the smoke (`FABER_CMD_SMOKE`, if set),
     comments G8/G9 on the issue, closes the issue, moves the board to `done` and
     runs `worktree.sh clean` (deletes the worktree and `feature/TASK-XXX`, local
     and remote). It refuses, changing nothing (exit 2), if the PR is open, if
     the trunk is not in `pr-open` (follow the recipe it prints) or if the branch
     is checked out in another worktree (release it and run again). Exit 3 = no
     network/`gh`, run again; exit 4 = partial, run again. With `FABER_GH=off` it
     checks the merge through git alone and cleans up. A red smoke does not
     reopen the demand: tell the Owner and propose a linked `/faber-bug`. A fact
     observed after the merge goes to the issue (`gh issue comment`). With
     `FABER_SONAR=on`, delete the mirror too: `faber/scripts/sonar-task.sh delete TASK-XXX`.
4. If `gate-check` blocks the transition, **do not force it**: report the
   pending items it listed and resolve them first.
5. Report the new state and the flow's next action (CLAUDE.md §4, *How to talk to the Owner*).

## Chaining (FABER_INTERACTION)

- **`gates`**: after **G1**, run `/faber-develop TASK-XXX` and then
  `/faber-validate TASK-XXX` without stopping (stop only at G6). After **G6**,
  run `/faber-pr TASK-XXX` (stop at G8). After **G8**, `close-task.sh` (G8/G9
  on the issue, cleanup) and that is all.
- **`step-by-step`**: stop at step 5 and wait for the Owner to call the next command.

The CTO's own gates (G2/G4/G5/G7) do **not** go through `/faber-approve` —
they are recorded inside the flow itself with `gate-set.sh ... --by cto` plus evidence.
G9 is recorded on the issue by `close-task.sh`.
