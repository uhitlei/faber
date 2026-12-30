---
description: Post-G6 — checks the gates, integrates the trunk, consolidates the documentation on the same branch, records G7 and opens the demand's single PR
argument-hint: TASK-XXX
---

# /faber-pr

Demand: **$ARGUMENTS**

Runs G7 and opens the demand's **single PR** (§12/§18-G7): code and
documentation (`@@FABER_SPECS_DIR@@/`) go together, reviewed in the same merge.
Precondition: G6 approved by @@FABER_OWNER_NAME@@ (through `/faber-approve`) and
state `ready-for-pr`. Merging the PR (G8) is **always the Owner's, on GitHub** —
you never merge, except into the trunk by contract (step 9). Run everything in the demand's worktree, on `feature/TASK-XXX`.

1. **Check the gates** in `state.yaml`: G1–G6 `approved`/`not-applicable`
   (self-approval of a human gate is impossible — but check anyway). Anything
   pending → stop and report.
2. **Integrate the trunk** into the demand's branch:
   `faber/scripts/evidence.sh TASK-XXX merge-trunk -- bash -c "git fetch origin @@FABER_TRUNK@@ && git merge --no-edit origin/@@FABER_TRUNK@@"`
   Conflicts: resolve them within the demand's scope; a conflict that needs a
   product decision → `clarification` with the Owner.
3. **Documentation on the same branch** (after the integration, to reduce
   conflicts in the specs): invoke `doc-writer` (skill `spec-sync`) with the
   minimum contract; it consolidates the specs, records the evidence and the
   handoff (`from_agent: doc-writer`) and commits on the branch. Anything left
   uncommitted (handoff, evidence)? `git add @@FABER_SPECS_DIR@@ faber/tasks/TASK-XXX && git commit -m "docs(TASK-XXX): consolidate specs"`.
   A demand with **no impact on the specs** (factory scripts only, a spike): do
   not invoke it; that is your decision, recorded in step 7 with `--no-docs "<reason>"`.
   A handoff with `convention-proposal:` → quote the rule in the PR description:
   the Owner's merge is the approval (refused → `git revert` the proposal commit).
4. **Post-integration sanity** (real evidence):
   `faber/scripts/evidence.sh TASK-XXX lint-post-merge -- @@FABER_CMD_LINT@@`
   `faber/scripts/evidence.sh TASK-XXX build-post-merge -- @@FABER_CMD_BUILD@@`
   `faber/scripts/evidence.sh TASK-XXX test-post-merge -- @@FABER_CMD_TEST@@`
   Red → fix it before going on (or regress with a reason).
5. **Record G7:**
   `faber/scripts/gate-set.sh TASK-XXX G7 approved --by cto --evidence "evidence/NN-merge-trunk.log"`
6. **Consolidate the PR description** in `faber/tasks/TASK-XXX/pr.md` by reading
   `spec.md`, `review.md`, `decisions.md` and `evidence/` — the structure is
   mandatory (§18-G7):
   - **What** (the scope delivered, the ACs) · **Why** (problem / value)
   - **How to test** (the short script from G6)
   - **Risk & rollback** (from the refinement / migration-safe; cite the migrations)
   - **Documentation** (what changed in the specs, or the reason for `--no-docs`)
   - **Evidence** (paths to the lint/build/test/e2e/static-analysis logs in the
     demand's folder) · **Spec:** `faber/tasks/TASK-XXX/spec.md`

   Commit it: `git add faber/tasks/TASK-XXX/pr.md && git commit -m "docs(TASK-XXX): PR description"`.
7. **Open the PR** (records `pr-open`, publishes the branch and only then creates
   the PR — nothing is committed after it):
   `faber/scripts/open-pr.sh TASK-XXX --title "type(scope): summary (TASK-XXX)"`
   (no impact on the specs: add `--no-docs "<why the specs do not change>"`).
   The gate-check on entering `pr-open` requires the doc-writer's handoff recorded
   after the last entry into `ready-for-pr`/`developed` **or** `--no-docs` with a
   reason; blocked → nothing was committed: fix it and run again (running again
   is safe). With `FABER_GH=off` it prints `PR=manual`: the Owner opens the PR
   with `pr.md` or makes the merge commit. Keep the word "merge" out of the title
   (H1 denies `gh pr` and "merge" on the same line).
8. **Report to the Owner** (CLAUDE.md §4, *How to talk to the Owner*): the PR link
   in 1 line + a reminder that the merge (G8, "Create a merge commit") is theirs;
   after the merge, `/faber-approve TASK-XXX G8` closes the demand.
9. **Only with `AUTONOMY=on` and `merge.automatic: true` in the contract** (§24): instead
   of stopping at step 8, go to the root and run `faber/scripts/merge-pr.sh TASK-XXX`; it
   checks, merges into the trunk and closes the demand. What to do with each exit:
   `/faber-bypass`.

Something changed after the PR was opened (review, conflict)? The documentation
is updated on the **same branch**: move the state back with a reason
(`transition.sh TASK-XXX in-development --reason "..."`), fix it, follow the flow
to `ready-for-pr` again and redo this command — the doc-writer runs again (a
consolidation older than the step back does not count) and `open-pr.sh` reuses the
open PR.

Without that contract, this command **always stops** at step 8 — G8 is human, in either interaction mode.
