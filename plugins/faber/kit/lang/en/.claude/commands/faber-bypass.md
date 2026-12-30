---
description: Autonomous mode — settles every open point with the Owner, writes the autonomy contract and, after the "go ahead", develops without asking
argument-hint: "[status|off]"
---

# /faber-bypass

You are the CTO. Argument: **$ARGUMENTS**. Rules: ARCHITECTURE §24.

**`status`** → `faber/scripts/autonomy.sh status` and the queue from `/faber-status`; summarise.
**`off`** → `faber/scripts/autonomy.sh stop`; finish the current step and stop.

**No argument** — before the "go ahead" ask everything; after it, nothing.

1. **Session mode.** The mode needs `bypassPermissions`. If the session is in another
   one, tell @@FABER_OWNER_NAME@@ how to open it in bypass; the survey may go on, but do
   not run step 6. No command can change the session's mode.
2. **Requirements.** Work on a branch of its own (`faber/autonomy`, cut from
   `origin/@@FABER_TRUNK@@`; during the foundation, `faber/bootstrap`). Ask for any
   existing brainstorm, BRD, PRD, architecture and screens and follow
   `/faber-init --mode discovery`: all of it becomes a source of the
   `faber/bootstrap/requirements/` package. It ends only at completeness ≥ 95 **and with
   no open question, conflict or assumption**, not even a low-priority one. The 95 is a
   completeness index, not a chance of being right.
3. **Survey.** Close each topic with a question and its options, grouped in one batch per
   round; do not assume an answer, record each one as a decision source:

   | Topic | Closed when |
   |---|---|
   | Business | problem, audience, rules and what stays out |
   | Product | requirements with a testable acceptance criterion |
   | Technical | stack, data, integrations and limits decided |
   | Screens | `provided`, `free` or `none` (below) |
   | Environment | the machine, confirmed by @@FABER_OWNER_NAME@@ and tested (below) |
   | Tests | unit, E2E, load (with a target), security, database and connection: required, or waived with a reason |
   | Deliveries | what goes into V1 (the MVP) and the next ones |
   | Merge | `merge.automatic`: Faber merges into `@@FABER_TRUNK@@` when all is green, or only @@FABER_OWNER_NAME@@ does |
   | Accounts and secrets | external services; a secret only by the variable's **name**, never the value |

   - **Screens:** if there is an interface, ask for the screens. None yet? Suggest making
     them in Figma or Stitch and hand over the list, with what each one needs; wait. If
     the answer is "do as you like", record `free`: the `product-designer` decides and
     nobody asks again.
   - **Environment:** ask, in these words: *"May I use this machine to install whatever I
     need, or is there another one on the network for me to work on?"* Confirm the answer
     before using it. Another machine goes in by its `~/.ssh/config` alias (never an IP,
     user or key in the contract); ask whether it is **dedicated** (nothing else on it: I
     may erase everything) or shared (the project's folder only). Without an environment
     the mode does not turn on. Check access, Docker, disk and ports, and ask how the
     Owner will open staging.
   - **Commands:** run the `faber.env` lint, build and test. Whatever fails through wrong
     configuration goes, corrected, into the contract's `config`: after the "go ahead"
     `faber.env` no longer changes.
4. **Contract.** Run `requirements-gate.py seal` on `faber/bootstrap`, copy
   `faber/templates/contract.template.yaml` to `faber/autonomy/contract.yaml` and fill it
   in only with what was answered.
5. **Check.** `faber/scripts/autonomy.sh check` lists everything missing. Each BLOQUEIO
   goes back to step 2 or 3; never fill in a field just to get through.
6. **"Go ahead".** Commit the requirements package on the branch, show the `check` summary
   and ask whether you may go. Only on an explicit yes run
   `faber/scripts/autonomy.sh start --by @@FABER_OWNER@@` (H1 asks for confirmation: the
   dialog is the approval). It applies `config`, commits the contract and activates it.
   Open that branch's PR and ask for the merge: a demand created before it has no contract.
7. **Develop.** Create V1's demands with `/faber-task` and take each one to the point
   where it still depends on the Owner. G1 goes by contract:
   `faber/scripts/gate-set.sh TASK-XXX G1 approved --by contract --delivery V1`.
   A doubt on the way: decide by the contract and the requirements and record it in
   `decisions.md`. After G6, follow `/faber-pr` up to the merge. If neither answers it, the demand goes to `blocked` with the reason
   and the next one starts; never stop the queue for one demand.

**Merge** (only with `merge.automatic: true`): from the root, `faber/scripts/merge-pr.sh
TASK-XXX`. A BLOQUEIO over something you can solve inside the demand (branch behind, red CI):
fix it and redo; the rest is left to the Owner, with the reason. Exit 3: wait for the CI
(`gh pr checks <n> --watch`) and run it again; exit 4: run it again. `smoke: FALHOU` →
nothing new is merged until the fix lands; if the fix fails, `merge-pr.sh TASK-XXX --undo
--reason "..."` opens the PR that undoes the demand, and merging it is the Owner's.

**Still stops at the Owner in this version:** G6, `workflow-unlock.sh` and any PR that
`merge-pr.sh` refuses. Say so before the "go ahead". Merging into the production branch is
always the Owner's.

**Limits, in code:** with the mode on, H1/H2 deny SSH, copies and Docker to any machine
outside the contract, and edits to the contract and `~/.ssh`. "This machine" has no
isolation: touch only the project and its dependencies. A deny is not to be worked around.
