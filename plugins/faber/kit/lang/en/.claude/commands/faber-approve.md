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
2. Record it (mechanics by script, with `@@FABER_OWNER@@` as the author):
   `faber/scripts/gate-set.sh TASK-XXX <gate> approved --by @@FABER_OWNER@@ --evidence "approved by @@FABER_OWNER_NAME@@ via /faber-approve on <date>"`
   (H1 asks for confirmation on this command: confirming the dialog **is** the approval.)
3. Unlock the flow's transition (§5/§6.2):
   - **G1** → `faber/scripts/transition.sh TASK-XXX in-development`
   - **G6** → `faber/scripts/transition.sh TASK-XXX ready-for-pr`
   - **G8** (the Owner has already merged on GitHub) → final consolidation on a
     `docs/TASK-XXX-specs` branch, which becomes the closing PR (`@@FABER_TRUNK@@`
     never receives a direct push, H1). **Before step 2**, in the demand's worktree:
     `git fetch origin @@FABER_TRUNK@@ && git switch -c docs/TASK-XXX-specs && git merge --no-edit origin/@@FABER_TRUNK@@`
     — it starts from the feature, which holds the `pr-open` commit; a commit
     made on `feature/TASK-XXX` after the merge never reaches the trunk. On that
     branch: record G8 (step 2); invoke `doc-writer` (skill `spec-sync`);
     commit what it left in the demand's folder, if anything:
     `git add faber/tasks/TASK-XXX && git commit -m "docs(TASK-XXX): handoff and evidence"`;
     record `gate-set.sh TASK-XXX G9 approved --by cto` and
     `transition.sh TASK-XXX done`; `git push -u origin docs/TASK-XXX-specs` and
     open the PR to `@@FABER_TRUNK@@`. A handoff with `convention-proposal:` →
     quote the rule in the PR body: the Owner's merge is the approval (refused →
     `git revert` the proposal commit).
     **Mandatory cleanup on entering `done`:**
     `faber/scripts/worktree.sh clean TASK-XXX` — closes the worktree and
     **deletes `feature/TASK-XXX`**, local and remote. Fail-closed (exit 2): it
     refuses if the remote one has a commit outside the trunk (no G8 merge) or
     the local one, outside the trunk and the local `docs/TASK-XXX-specs`. With
     `FABER_SONAR=on`, delete the mirror too: `faber/scripts/sonar-task.sh delete TASK-XXX`.
4. If `gate-check` blocks the transition, **do not force it**: report the
   pending items it listed and resolve them first.
5. Report the new state and the flow's next action (CLAUDE.md §4, *How to talk to the Owner*).

## Chaining (FABER_INTERACTION)

- **`gates`**: after **G1**, run `/faber-develop TASK-XXX` and then
  `/faber-validate TASK-XXX` without stopping (stop only at G6). After **G6**,
  run `/faber-pr TASK-XXX` (stop at G8). After **G8**, finish G9 → `done` →
  cleanup.
- **`step-by-step`**: stop at step 5 and wait for the Owner to call the next command.

The CTO's own gates (G2/G4/G5/G7/G9) do **not** go through `/faber-approve` —
they are recorded inside the flow itself with `gate-set.sh ... --by cto` plus evidence.
