# Faber — a software factory with agents · @@FABER_PROJECT@@

> **Kit version:** 2.2.0 · A portable reference architecture, derived from a
> factory operated in production and generalised.
> **This project's configuration:** `faber/config/faber.env`. Human approver:
> **@@FABER_OWNER_NAME@@** (`@@FABER_OWNER@@`). Trunk: `@@FABER_TRUNK@@` ·
> production: `@@FABER_MAIN@@`.
>
> The section numbering is **stable** — agents, skills, commands and hooks cite
> it (`§N`). When adapting this document to your project, edit the content,
> never the numbering.

---

## 1. Executive summary

The factory turns a request in plain language into a pull request ready to
merge, passing through specification, double refinement, development, review,
parallel validations and local acceptance — with **verifiable evidence at every
gate** and the human approver kept at three decision points: **Ready for
Development (G1)**, **My Review (G6)** and **Merge (G8)**.

Implemented with Claude Code's native mechanisms:

- **1 orchestrator (the CTO)** = the main session, governed by `CLAUDE.md`.
- **10 specialised subagents** (6 in the standard flow + 4 conditional), each with an isolated context, and tools and a model chosen by risk.
- **10 skills** of operational knowledge (evidence, specs, migrations, the local environment, E2E, the design system, frontend craft, consolidation, discovery, readiness) + sonar-gate (optional module).
- **13 commands** (`/faber-init`, `/faber-bypass`, `/faber-discovery`, `/faber-task`, `/faber-bug`, `/faber-spike`, `/faber-incident`, `/faber-status`, `/faber-resume`, `/faber-approve`, `/faber-develop`, `/faber-validate`, `/faber-pr`).
- **8 deterministic hooks** that enforce the inviolable rules in code, parameterised by `faber/config/faber.env`.
- **GitHub Issues (plus an optional Projects v2 board)** as visible tracking; **files versioned on the demand's branch** as the source of truth; **`@@FABER_SPECS_DIR@@/`** as the canonical destination.

Principles: minimum context per agent · evidence before conclusion · separation
of planning from execution · templates proportional to the risk · mechanics
without an LLM wherever a script will do.

---

## 2. Understanding the scenario

<!-- Filled in by /faber-init with facts about the project (stack, branches, CI,
     the specs base, operations, the Owner's decisions). Until then, the
     configuration stands. -->

- **Product:** @@FABER_PROJECT@@ — {{domain, stage, user personas}}.
- **Stack:** {{...}}.
- **Git/CI:** `feature/* → PR → @@FABER_TRUNK@@ → @@FABER_MAIN@@`; CI: {{jobs}}.
- **Canonical base:** `@@FABER_SPECS_DIR@@/` (globals 00–08 + features).
- **Operation:** @@FABER_OWNER_NAME@@ is the single approver; the interaction mode is `FABER_INTERACTION`.

## 3. Assumptions

- **P1** — The Projects v2 board (when `FABER_BOARD=on`) has a Status field with the 9 macro columns (§6.1); the factory only manages issues carrying the `faber` label.
- **P2** — Tokens for external tools arrive exclusively through environment variables, referred to by **name**; never versioned.
- **P3** — A demand's artifacts (spec, handoffs, evidence) are committed on its own feature branch. Evidence over 2 MB is referenced, not committed.
- **P4** — The local environment (skill `local-env`) is disposable: the agent has full autonomy in it, with no approval.
- **P5** — The baseline DoD is the pre-merge checklist in `04-DEPLOYMENT.md §10`, extended by the factory's gates.
- **P6** — `FABER_LANG` governs specs, issues, handoffs and gate messages.

---

## 4. General architecture

### 4.1 Layers

| Layer | Component | Role |
|---|---|---|
| **Orchestration** | The main session = the **CTO** (`CLAUDE.md` + the commands) | Single entry point, classification, flow, subagents, gates, consolidation, escalation |
| **Specialised execution** | Subagents in `.claude/agents/` | An isolated context per responsibility; restricted tools and model |
| **Operational knowledge** | Skills in `.claude/skills/` | Procedures loaded on demand |
| **Operating interface** | Commands in `.claude/commands/` | Standardised entry points |
| **Deterministic enforcement** | Hooks in `.claude/hooks/` + `faber/config/faber.env` | Inviolable rules applied in code |
| **State and audit** | `faber/tasks/TASK-XXX/` (on the branch) + the issue + the board | `state.yaml` is the machine source; the issue is the human mirror; the board is the kanban |
| **Canonical destination** | `@@FABER_SPECS_DIR@@/` | The doc-writer's final consolidation |

### 4.2 The name "CTO"

It communicates gate authority and delegation — exactly the behaviour wanted —
and it is short to type in commands.

### 4.3 Why the CTO is not a subagent

Subagents are invoked by the main session and **do not invoke other subagents**.
So the orchestrator has to be the main session: (a) `CLAUDE.md` is its
constitution; (b) all parallelism is fired by the CTO; (c) subagents return
handoffs in files and the CTO decides the next step. That eliminates, by
construction, loops between agents outside the orchestrator's control.

### 4.4 Git strategy

The recommended model: **GitHub Flow plus an integration branch**
(`@@FABER_TRUNK@@` = continuous staging; `@@FABER_MAIN@@` = production, only by
promotion). The factory's rules: production only receives merges coming from the
trunk; G7 verifies that the feature branch is up to date with the trunk before
the PR. If the project uses a single trunk (`FABER_TRUNK=main`), the flow is the
same with one step fewer.

---

## 5. The flow, as a diagram

```text
OWNER ──/faber-task──▶ CTO (main session, Opus)
                    │ 1. interprets + consults specs/ + classifies the type (§14)
                    │ 2. creates TASK-XXX: the issue (label faber) + the branch feature/TASK-XXX
                    │    (in its own worktree) + faber/tasks/TASK-XXX/{state.yaml, spec.md}
                    │ 3. selects the flow by type
                    ▼
     ┌── SPECIFICATION ─────────────────────────────────────────────┐
     │ product-owner (Sonnet)      → business spec, stories, ACs     │
     │   ∥ qa (Sonnet)             → testability, scenarios, matrix  │
     │   ∥ product-designer (Opus, if UX/UI) → direction, states, DS │
     │ (a technical demand: the CTO or the senior-developer specs it)│
     └──────────────────────────────────────────────────────────────┘
                    ▼
     ┌── TECHNICAL REFINEMENT (double, independent) ────────────────┐
     │ CTO produces analysis A ∥ senior-developer (Opus) analysis B │
     │ CTO compares → divergences → at most 2 rounds of rebuttal    │
     │ consensus ≥ objective criteria OR escalate to the OWNER      │
     │ devsecops (Sonnet) → pipeline/secrets/infra impact → tasks   │
     │ db-guardian (Opus, if the database) → model/RLS pre-analysis │
     │ ui_impact declared in state.yaml                             │
     └──────────────────────────────────────────────────────────────┘
                    ▼
   ══ GATE G1 · READY FOR DEVELOPMENT ══ (OWNER — an objective DoR)
                    ▼
     senior-developer (Opus) → frontend-developer (Opus, if a screen):
     implement only the approved scope,
     tests, lint/build/test locally → evidence → traceable commits
                    ▼
   ══ GATE G3 · DEVELOPED ══ (gate-check.sh inspects the evidence)
                    ▼
     code-reviewer (Opus, clean context — only the diff + the spec)
     → opinion → tasks → the CTO is the review's final gate (G4)
                    ▼
     ┌── PARALLEL VALIDATIONS ──────────────────────────────────────┐
     │ qa → E2E (if ui_impact) + ACs + regression + evidence        │
     │ db-guardian (if the database) → migration, RLS, GRANT, rollback │
     │ devsecops → static analysis (skill sonar-gate) or the CI     │
     └──────────────────────────────────────────────────────────────┘
                    ▼
   ══ GATE G5 · TECHNICAL VALIDATION ══ (all green, or a formal exception)
                    ▼
     /faber-validate → the local environment + build → a test script on the issue
                    ▼
   ══ GATE G6 · MY REVIEW ══ (the OWNER tests and approves)
                    ▼
     /faber-pr → the CTO checks the gates + integrates the trunk → doc-writer
     (Sonnet), on the feature branch itself: specs/ + CHANGELOG + diagrams
     → sanity → G7 → the consolidated description (what/why/how to test/risk/
     rollback/documentation) → open-pr.sh: pr-open published, then the single PR
                    ▼
   ══ GATE G8 · MERGE ══ (the OWNER, on GitHub; a merge commit. By contract: §24)
                    ▼
     DERIVED done (pr-open reaches the trunk through the merge) → /faber-approve G8
     → close-task.sh: G8/G9 on the issue, issue closed, board, worktree.sh clean
     (no commit, no PR)
```

At every point: transitions written to `state.yaml` + a comment on the issue +
the board's column moved by a script (`transition.sh`), with no LLM consumed.
With `FABER_INTERACTION=gates`, the CTO chains the stretches between human gates
without stopping; with `step-by-step`, it stops at the end of each command.

---

## 6. The state machine

### 6.1 Three projections of the same state

1. **`state.yaml`** — the machine source of truth: the state, timestamps, and the gates with their approver and evidence.
2. **The issue** — the human mirror: the label `state:<fine>` plus gate comments.
3. **The Projects v2 board** (optional) — a Status field with **9 macro columns**: `Backlog · Specification · Ready for Dev · In Development · Review & Validation · My Review · PR Open · Done · Blocked`.

### 6.2 Fine states and transitions

| # | State | Column | Responsible | Entry / required artifacts | Exit / evidence |
|---|---|---|---|---|---|
| 1 | `intake` | Backlog | CTO | The request received | The type classified; the ID issued; the issue + branch + folder |
| 2 | `clarification` | Backlog | CTO → Owner | A critical ambiguity | The answers recorded in the spec |
| 3 | `specifying` | Specification | PO (or the CTO/developer if technical) | The flow selected | `spec.md` at the template's level; clear ACs; doubts cleared or escalated |
| 4 | `refinement` | Specification | CTO + senior-developer (+ devsecops, db-guardian) | The spec is ready | `refinement.md` (A and B, divergences resolved and trade-offs); DevSecOps tasks; `ui_impact` |
| 5 | `ready-for-dev` | Ready for Dev | **Owner** (G1) | The DoR at 100% (§18) | The approval recorded (`/faber-approve`) |
| 6 | `in-development` | In Development | senior-developer (+ frontend-developer, if a screen) | G1 approved | The scope implemented; tests; lint + build + test green (logs) |
| 7 | `developed` | In Development | gate-check.sh | The G3 evidence | The branch pushed |
| 8 | `code-review` | Review & Validation | code-reviewer + CTO | `developed` + the branch on the remote | An opinion with no critical blocker |
| 9 | `validation` | Review & Validation | qa ∥ db-guardian ∥ devsecops ∥ product-designer | G4 approved + `review.md` | E2E (if UI) + ACs + database + static analysis green |
| 10 | `my-review` | My Review | **Owner** (G6) | G5 green; the environment ready; the script on the issue | "TASK-XXX validated" |
| 11 | `ready-for-pr` | My Review | CTO (G7) + doc-writer | G6 approved | The branch updated with the trunk; the specs consolidated on the branch itself; the PR description |
| 12 | `pr-open` | PR Open | **Owner** (G8) | G7 + the documentation consolidated (the doc-writer's handoff after the last entry into `ready-for-pr`, or `doc_sync: not-applicable` with a reason); the PR is born afterwards (`open-pr.sh`) | The merge performed by the Owner on GitHub (a merge commit) |
| 13 | `done` | Done | CTO (G9) | **Derived**: the trunk copy in `pr-open` (§6.3) | G8/G9 on the issue, the issue closed, **the branch deleted** — `close-task.sh`, no commit |
| 14 | `blocked` | Blocked | whoever blocked it | A mandatory reason | It returns to the state it came from |
| 15 | `cancelled` | — (the issue is closed) | **Owner** | An explicit decision (`--reason`) | The reason recorded |

**General rules:** no transition without `gate-check.sh`; a regression only with
a reason; reopening a `done` demand creates a **new linked demand**
(`related_to`); `blocked` remembers the state it came from; every transition = a
commit to `state.yaml` + a comment on the issue + the board.

### 6.3 The authoritative copy among divergent sources

A demand can exist in several copies of `state.yaml` (active worktrees and git
refs). **The authoritative copy is the one with the highest `updated_at`**,
sweeping every known source. A `state` outside the closed list of 15 is an
**invalid read**, never a state, and it never beats a valid copy. Every
aggregating reader (e.g. `faber/dashboard/`) implements this rule and, over the
chosen copy, applies the derived `done` (below): without it, a finished demand
shows up as `pr-open`.

**Derived `done`:** `state.yaml` enters the trunk with `state: pr-open` (the PR's
last commit) and only the merge takes a `pr-open` to the trunk. So **the trunk copy
(`origin/@@FABER_TRUNK@@`; with no remote, the local branch) in `pr-open` = PR
merged = effective state `done`**; on the demand's branch, `pr-open` still means
"awaiting the merge". `faber/scripts/effective-state.sh` computes it (`--all` reads
every demand at once; local refs, no network; a stale ref does not derive —
`open-pr.sh` runs `git fetch` on the trunk first; `gate-set.sh`/`gate-check.sh` do
not). Consequences: on the trunk, a finished demand shows `pr-open` with G8/G9
`pending` — the record of G8/G9 is on the issue (`close-task.sh`); `gate-set.sh`
and `gate-check.sh` treat the derived `done` as `done` (nothing is recorded or
transitioned after the merge), and `gate-check.sh` blocks the transition to `done`
(the closing is `close-task.sh`). The expected merge is "Create a merge commit":
squash/rebase leaves the commits outside the trunk and `worktree.sh clean --check`
refuses the cleanup.

---

## 7. Mandatory agents

| Agent | Kind | Model | Core responsibility | Does not do | Reads | Writes |
|---|---|---|---|---|---|---|
| **CTO** | Main session | Opus | Single entry point; classification; the flow; subagents; double refinement (A); the gates; consolidation; escalation | Implement code; approve human gates | Everything | `faber/`, the issue and the board (through scripts) |
| **product-owner** | Subagent | Sonnet | The business spec: problem, value, scope, rules, stories, ACs | Invent a business rule; decide architecture | The specs, the demand's spec | `spec.md`, the handoff |
| **senior-developer** | Subagent | **Opus** | Analysis B; implementing the approved scope; tests; evidence; commits | Change the scope; touch applied migrations, CI or the trunk | The specs, the code, the spec + refinement | Code, new migrations, tests, evidence, the handoff |
| **code-reviewer** | Subagent | **Opus** | The clean-context review (the diff + the spec + the conventions) | Fix code; approve its own opinion | The diff, the spec, 06/03 | `review.md`, the tasks |
| **qa** | Subagent | Sonnet | Spec phase: testability, scenarios, the matrix. Validation: E2E, ACs, regression, evidence | Relax a criterion; validate without running it | The spec, 05-TESTING, the tests | Scenarios in the spec, E2E tests, evidence, the handoff |
| **devsecops** | Subagent | Sonnet | The impact on pipeline, secrets, infra, deployment and rollback; operates `sonar-gate` or reads the CI | Edit workflows without an approved task; handle secrets | The workflows, 04, 07 | Tasks in the spec, evidence, the handoff |
| **doc-writer** | Subagent | Sonnet | In `/faber-pr`, before the PR, on the feature branch: consolidates the spec into `@@FABER_SPECS_DIR@@/` (17 sections), the CHANGELOG, the diagrams | Change code; rewrite decisions | The demand's folder, the specs | The specs, the archiving |

**Why a separate `code-reviewer`:** the review's value comes from the clean
context — the reviewer does not carry the implementer's reasoning. **Why the
`doc-writer`:** the canonical base requires syncing on every change — a distinct
responsibility, with its own context; it runs before the PR so the
documentation is reviewed together with the code.

## 8. Conditional agents

| Agent | Model | Triggered when | Responsibility |
|---|---|---|---|
| **business-analyst** | **Opus** | There are discovery or brainstorm sources, or new business evidence | Evidence, requirements, BRD/PRD, questions and readiness; before the PO (§23) |
| **db-guardian** | **Opus** | There is data or database impact | The pre-analysis during refinement; at validation: the migration (GRANT/RLS/policy/indexes/integrity), destructiveness, compatibility, rollback, improper exposure |
| **product-designer** | **Opus** | There is UX/UI impact | Spec: the project's own visual direction, flows, states, reuse of the design system. Validation: a score for the rendered screen, accessibility, tokens; `rejected` = a red G5 |
| **frontend-developer** | **Opus** | A new screen, a redesign or a visual change | Implements the interface from `design.md`, after the senior-developer; checks the rendered screen on phone and desktop |

## 9. Roles considered, and where they live

| Role | Verdict |
|---|---|
| Architect | A stage: the double CTO × developer refinement **is** the architecture function |
| Security engineer | A checklist and a skill: 03-SECURITY + devsecops + db-guardian + the reviewer |
| SRE / observability | The devsecops checklist |
| Incident commander | The `/faber-incident` command (a CTO mode) |
| Performance | The reviewer's checklist + the project's limits |
| Accessibility | The product-designer's checklist |
| Release manager | Human + CI (the merge is the Owner's) |

## 10. RACI matrix

| Activity | Owner | CTO | PO | Dev | Reviewer | QA | DevSecOps | DB-G | Designer | Doc |
|---|---|---|---|---|---|---|---|---|---|---|
| Classification and triage | I | **R/A** | — | — | — | — | — | — | — | — |
| Business spec | C | A | **R** | — | — | C | — | — | C | — |
| Test scenarios | I | A | C | — | — | **R** | — | — | — | — |
| UX/UI design | C | A | C | — | — | — | — | — | **R** | — |
| Technical refinement | C* | **R/A** | — | **R** | — | — | C | C | — | — |
| G1 | **A** | R | I | I | — | I | I | I | I | — |
| Implementation | I | A | — | **R** | — | — | — | — | — | — |
| Code review | I | **A** | — | I | **R** | — | — | — | — | — |
| E2E / AC validation | I | A | — | I | — | **R** | — | — | — | — |
| Database validation | I | A | — | I | — | — | — | **R** | — | — |
| Static-analysis gate | I | A | — | I | — | — | **R** | — | — | — |
| G6 | **R/A** | I | — | — | — | — | — | — | — | — |
| PR (G7) | I | **R** | — | C | — | — | — | — | — | — |
| Merge (G8) | **R/A** | I | — | — | — | — | — | — | — | — |
| Consolidating the specs (before the PR) | I | A | — | — | — | — | — | — | — | **R** |

Dev = the senior-developer or, for the interface, the frontend-developer. When a screen is validated, the Designer is R for the visual verdict.

\* Consulted only when consensus is not reached in 2 rounds.

---

## 11. Skills

| Skill | Used by | The problem it solves | Module |
|---|---|---|---|
| `requirements-discovery` | BA, CTO | Evidence, elicitation and traceable documents | discovery |
| `requirements-readiness` | BA, CTO, QA | Verifiable completeness and the revision seal | discovery |
| `spec-task` | CTO, PO | Proportional templates by type + the filling rules | core |
| `evidence` | everyone | Runs the real command and records stdout/stderr + exit code + timestamp | core |
| `spec-sync` | doc-writer | RFC consolidation (17 sections), the CHANGELOG, the diagrams, without duplicating | core |
| `migration-safe` | dev, db-guardian | The migration template, destructiveness, the reverse rollback | `FABER_MIGRATIONS_DIR` |
| `local-env` | dev, qa | The disposable local environment; validates the target is local before destroying anything | `FABER_LOCAL_ENV` |
| `e2e-runner` | qa | E2E execution with the project's patterns, and qualifiable evidence | `FABER_E2E` |
| `sonar-gate` | devsecops, CTO | Per-demand static analysis (the mirror project) with a Critical ∪ High verdict and a ratchet | `FABER_SONAR` (optional: install.sh --sonar on) |
| `design-system-check` | designer, frontend, reviewer | The hardcoded-colour grep + the manual checklist | `FABER_DESIGN_SYSTEM` |
| `frontend-craft` | designer, frontend | Generic interfaces: visual direction, construction, screen review and the `ui-slop-check.sh` detector | core |

Board sync is a script (`board.sh`), not a skill: zero LLM.

## 12. Commands

| Command | What it does |
|---|---|
| `/faber-init` | Bootstrap: reads `faber/bootstrap/CONTEXT.md` (the mode `install.sh` detected) and generates the specs, config and backlog |
| `/faber-bypass [status\|off]` | Autonomous mode (§24): survey, contract and "go ahead" |
| `/faber-discovery TASK-XXX <sources>` | Discovery on an existing demand; clarification, BRD/PRD and the handoff to the PO |
| `/faber-task <description>` | The standard entry point: classifies, creates TASK-XXX (issue + branch + folder, in a worktree) and starts the flow |
| `/faber-bug <description>` | A shortcut: requires a **reproduction** before the spec |
| `/faber-incident <description>` | The fast flow: containment → diagnosis → fix → post-mortem (the Owner synchronous) |
| `/faber-spike <topic>` | A timeboxed investigation; the output is a mini-ADR |
| `/faber-status [TASK-XXX]` | The consolidated state, read from disk and from `gh` |
| `/faber-resume TASK-XXX` | Rebuilds the context from disk in its own worktree and continues |
| `/faber-approve TASK-XXX <gate>` | Records the Owner's approval (G1/G6) and unlocks the transition; at G8 it only runs `close-task.sh` (G8/G9 on the issue, cleanup) |
| `/faber-develop TASK-XXX` | Post-G1: implementation → G3 → review → G4 → validations → G5 |
| `/faber-validate TASK-XXX` | Prepares G6: the environment + the build + the script on the issue |
| `/faber-pr TASK-XXX` | Post-G6: integrates the trunk, doc-writer on the branch itself, sanity, G7 and the single PR (`open-pr.sh`) |

## 13. Hooks (deterministic enforcement)

| # | Event | Rule enforced |
|---|---|---|
| H1 | `PreToolUse` (Bash) | **Deny**: push/merge/commit involving the trunk or production · `gh pr merge` · a writing `gh api` against merges, protected refs or workflows · `push --all`/`--mirror` (or a refspec with `*`) · a command that names `state.yaml` without being a reader (`cat`, `grep`, `sed -n`, `yq` without `-i`…), `git` or `faber/scripts/*`, and a redirection to it (in any mode) · a a `find`/`xargs` handing `state.yaml` to a writer · a `git checkout`/`git restore` that brings back a `state.yaml` from `faber/tasks` (switching branches passes) · tokens from `FABER_REFS_DENY` · regexes from `FABER_CMDS_DENY`. **Ask**: `git reset --hard` and `git clean -f` · tokens from `FABER_REFS_CONFIRM` · regexes from `FABER_CMDS_CONFIRM` · shell writes to H2's paths · a `gate-set` marking G1/G6/G8 as `approved` and `workflow-unlock.sh` (the confirmation IS the Owner's decision). H1 judges each command's argv, including `$(...)`, backticks, `bash -c`, `eval` and `git`/`gh` in any position; the text of `git commit -m` is not a command. **Warning** (`no-verify`; deny with the slug in `FABER_GUARDS_BLOCK`): skipping the git hooks (`--no-verify`, `-n` on commit, `core.hooksPath`, `HUSKY=0`…, `chmod -x`/`rm`/`mv` in `.husky/` or `.git/hooks/`) |
| H2 | `PreToolUse` (Write/Edit) | **Deny**: `FABER_SECRET_FILES` · `FABER_PROTECTED_PATHS` · a migration whose timestamp is already in the history · a `faber/tasks/*/state.yaml` edit that changes a key other than `ui_impact`/`discovery`/`pr`/`related_to` (the rest only through `new-task.sh`, `transition.sh`, `gate-set.sh`, `workflow-unlock.sh`, `lane.sh`). **Allow/Ask**: `.github/workflows/*` (allow with the Owner's `workflow_unlock`; otherwise ask). **Ask**: `.claude/settings.json`, `.claude/hooks/*`, `faber/config/faber.env`. **Warning** (`lint-config`; ask/deny with the slug in `FABER_GUARDS_BLOCK`): editing a lint config or git hook (`.husky/*`, `.pre-commit-config.yaml`, `lefthook*.yml`) that already exists (creating one is free) |
| H3 | `PostToolUse` (a Write in migrations) | Validates the placeholders and the statements in `FABER_MIGRATION_CHECKS`; warns and notes the pending item in the demand's log |
| H4 | `PostToolUse` (git commit) | `type(scope): description` + a `TASK-XXX` reference on a demand's branch |
| H5 | `SubagentStop` | A handoff in the §17 format, with evidence that exists; records the invocation (anti-loop), with the `model` read from the transcript and the state's `lane`. On a `feature/TASK-N` branch it reads only TASK-N's handoffs; an already recorded one writes nothing |
| H6 | `SessionStart` | The minimum context: active demands, the interaction mode, reminders; or a warning that the bootstrap is pending; an H1/H2 self-test, plus their wiring in `.claude/settings.json` (speaks only on failure) |
| H7 | `PreCompact` | A checkpoint: warns about uncommitted demand artifacts |
| H8 | `Stop` | Expensive-conversation warning: when the main conversation's context passes `FABER_CONTEXT_WARN_TOKENS` (default 150000; `0` turns it off) it suggests a new session + `/faber-resume`; repeats every 50k more; never blocks |

**How H1 judges.** First each simple command's argv: `git`/`gh` count in any position (behind `strace`, `flock`, `find -exec`…), and `bash -c`, `su -c`, `watch '…'`, `eval`, `$(...)` and an assignment's value are read again as a command. Then comes the **floor**: the v2.0.0 rules (plus `git reset --hard`/`git clean -f`) over the raw text still apply, minus what is certainly not a command (a `-m`/`--title`/`--body`/`--reason` message of `git`/`gh`/`faber/scripts/*`, the `new-task.sh` title and the `board.sh comment` text, a heredoc body that becomes a `git`/`gh` message or a file the line does not run, a reader such as `echo`/`grep` at the top of the line, a command the argv already judged as `git`/`gh`) — H1 is never more lenient than v2.0.0. So `-c remote.origin.push=…`, `git config remote.*.push`, `push.default` and an alias with `push` count as a push. `$'…'` quotes count decoded. A command that cannot be split (a shell reading from a pipe) falls to the raw text, where `--all`, `--mirror`, `+ref`, `:ref` and `*` also apply. `checkout`/`switch` change the branch of the next command only when the link is `&&` (after `;` or `||` both the new and the real branch count); a checkout with a file (`git checkout develop a.js`) does not switch branches and `checkout -` goes back to the previous one; a directory that does not resolve (`cd "$X"`, `git -C "$(pwd)"`) also uses the session's branch. A shell write to an H2 path counts with the utility in any position (`flock … cp`, `find -exec rm`) and through `xargs`. For `state.yaml` there is a list of who may **read** it: a command that names the file passes only if it is a reader (`[[` included), `git` or a factory script; anything else is denied, and on a line that names the file (or under `faber/tasks/`, after a `cd`) a command fed by a variable, a glob, `{a,b}` or `xargs` is denied too. An accepted false positive: read `state.yaml` in a command separate from `npm test -- --grep "x*"`, from `python3` and from a `cp` that copies the file. An honest limit: H1 prevents accidents and shortcuts, it **is not a sandbox** — a command built at run time (base64, `printf` in pieces, a script written on one line and run on another, an alias or a function) gets through. What really protects `main`/`develop` is branch protection on GitHub.

**Bypass mode** (`FABER_BYPASS=on`, the default). When the session runs in `bypassPermissions`, nobody is necessarily watching — and a hook's `ask` opens a dialog even in that mode, stalling the session. So H1/H2 read `permission_mode` and **never ask for confirmation**: tokens from `FABER_REFS_CONFIRM` and regexes from `FABER_CMDS_CONFIRM` go through; shell writes to H2's paths, `git reset --hard`/`git clean -f`, `.github/workflows/*` without a `workflow_unlock` and the factory's own guardrails become a **deny** (the CTO records the item for the Owner at the next gate and carries on). Every deny stays as it is. The only stops left are human ones: a `gate-set` marking G1/G6/G8 as `approved` and `workflow-unlock.sh` still ask. H3/H4/H5 are unchanged — they hand the reason back to the agent without stalling the session. `FABER_BYPASS=off` makes the hooks ignore the session's mode.

## 13-bis. Integrations

| Integration | Use | Module |
|---|---|---|
| The `gh` CLI | Issues, labels, comments, Projects v2, PRs, CI checks | `FABER_GH` / `FABER_BOARD` |
| The local environment (Docker or the project's CLI) | `local-env.sh` delegates to `FABER_CMD_LOCAL_*` | `FABER_LOCAL_ENV` |
| Static analysis (the SonarQube API) | `sonar-task.sh` + `sonar-gate.sh` (the token by name) | `FABER_SONAR` |
| CI (GitHub Actions or equivalent) | Consumed as evidence (`gh run`) | — |
| The local dashboard (Flask) | A kanban plus telemetry from the transcripts | `FABER_DASHBOARD` |

---

## 14. Flows by demand type

| Type | Variations on the standard flow | Agents |
|---|---|---|
| `feature` (new functionality / evolution) | The full flow | Everyone (the conditional ones by impact) |
| `bug` | **Reproduction is mandatory before the spec**; a reduced spec (repro + root cause + fix + regression) | CTO, dev, qa, reviewer |
| `incident` | Containment → diagnosis → fix → **the post-mortem becomes the spec**; compressed gates with the Owner synchronous; nothing straight to production | CTO, dev, devsecops (+ db-guardian) |
| `tech-debt` | The PO is skipped — the CTO or the developer specifies it; QA is proportional | CTO, dev, reviewer, qa |
| `security` | DevSecOps leads the spec; db-guardian if data is involved; handled discreetly (no exploit in a public issue) | devsecops, dev, db-guardian, reviewer |
| `infra` | DevSecOps leads; **every workflow diff requires the Owner's review** | devsecops, CTO |
| `database` | db-guardian **from the refinement onward**; `migration-safe` is mandatory | db-guardian, dev, reviewer |
| `docs` | Straight to the doc-writer; the only gate is the CTO's review | doc-writer, CTO |
| `spike` | A timebox at intake; **the output is a mini-ADR**, with no implementation; it may spawn children | CTO, dev |
| `design` | The designer leads; the frontend-developer only at implementation | designer, frontend, reviewer |

**Fast lane** (`lane: fast`; only `faber/scripts/lane.sh` writes `lane` and `lane_size`). The CTO proposes it with `lane.sh TASK-XXX fast <files> --lines <N>` for a `feature`, a `bug` (with a red `repro`) or a `tech-debt` with no new screen, route, event or API field and no design doubt. The script refuses, writing nothing, above `FABER_FAST_MAX_FILES` files or `FABER_FAST_MAX_LINES` lines, on a risky path (`FABER_FAST_DENY_PATHS` plus the fixed list: `.github/`, `.claude/`, `faber/`, the global specs, secrets, `FABER_PROTECTED_PATHS`, migrations, dependency manifests and lockfiles), with a new file that is not a test, with discovery, or with G1 already decided. Accepted: `lane_size.planned` and G2 `not-applicable`. The flow: a short `spec.md` and a `refinement.md` with analysis A only → `specifying → ready-for-dev` → the Owner's G1 ("fast lane" + size) → the senior-developer on Sonnet (Opus after a failed G3 or a `blocked` review) → G3 → a clean-context Opus review (G4) → the CTO's G5 with script evidence → G6 → G7 → G8. On every destination from `developed` to `pr-open`, `transition.sh` runs `lane.sh check` on the real diff (merge-base with the trunk) and records `lane_size.actual`; over the limit (size, a binary, a submodule, a symlink, risk, a new non-test file, a bug with no test, a git error) → **promoted**: `lane: full`, G1–G5 `pending`, back to `refinement` and on through the full flow, with G1 again. The CTO can also promote with `lane.sh full --reason`. A promoted demand never goes back to `fast`. A commit made after `pr-open` does not go through `lane.sh check` (the Owner's G8 still applies). `FABER_FAST_MAX_FILES=0` turns the lane off. `lane.sh` exits: 0 ok · 1 refused or blocked, nothing written · 2 usage, YAML or git · 3 promoted (from `ready-for-dev` to `pr-open`, already back in `refinement` on its own).

**The demand's ID is the issue number** (`TASK-<issue#>`); with no GitHub
(`FABER_GH=off`), a local counter in `faber/tasks/.counter`.

## 15. The harness — anti-failure mechanisms

| Problem | Mechanism |
|---|---|
| Loops between agents | Subagents do not invoke each other, and H5 counts invocations: **at most 2 of the same subagent for the same task without a change of input** → the 3rd becomes `blocked` + escalation; refinement with ≤ 2 rebuttals; 3rd review return unapproved = `review-rounds` (reset by a new G1) |
| Circular approval | G1/G6/G8 only accept the approver in `_schema.owner`; `gate-check.sh` rejects self-approval; H1 asks for human confirmation on a `gate-set` of those gates |
| Loss of context | `state.yaml` + `spec.md` + `decisions.md` + the handoffs on disk; `/faber-resume`; H7 |
| Scope creep | The refinement declares the likely files; the diff is checked against the scope; the reviewer checks the diff against the spec |
| Agents overwriting each other | Only the senior-developer and, after it, the frontend-developer edit code in `in-development`, never together; each agent writes to its own files |
| A false claim of execution | `evidence.sh` records the real output; the gates inspect the file; E2E only counts with 5 conditions in the same log |
| Advancing with no evidence | A deterministic `gate-check.sh` on every transition |
| Redundant files | A fixed naming convention; `spec-sync` is a merge, never duplication |
| Excess tokens | Handoffs by path; the minimum contract; scripts with no LLM; progressive disclosure |
| Unrecorded decisions | `decisions.md` per demand (mini-ADRs); trade-offs persisted |

## 16. Directory structure

```text
CLAUDE.md                      # The CTO's constitution (lean)
.claude/
├── settings.json              # permissions + the hooks' registration
├── agents/                    # 10 subagents
├── skills/                    # 10 skills (+ optional sonar-gate)
├── commands/                  # 13 commands
└── hooks/                     # H1–H8 + faber_config.py + test-h1-h2.sh
faber/
├── ARCHITECTURE.md            # this document
├── config/faber.env           # the configuration (a single source, read by scripts and hooks)
├── bootstrap/                 # CONTEXT.md, modes/*.md, PERGUNTAS.md, BACKLOG.md
├── templates/                 # state.template.yaml · spec-*.template.md · migration · handoff · PRD/BRD · specs-global/ · requirements/
├── scripts/                   # gate-check · transition · gate-set · new-task · worktree · evidence · review-diff · diff-scan · lane · board · workflow-unlock · local-env · design-system-check · ui-slop-check · the test suites
├── dashboard/                 # (optional: --dashboard on) a local web kanban + telemetry
└── tasks/
    └── TASK-052/              # travels on the feature branch
        ├── state.yaml · spec.md · refinement.md · decisions.md · tasks.md · review.md
        ├── handoffs/          # NN-<agent>-to-cto.md
        └── evidence/          # NN-*.log (≤ 2 MB per file)
@@FABER_SPECS_DIR@@/
├── README.md · global/00–08 · features/NN-name/SPEC.md · assets/diagrams/
```

## 17. Handoff contracts

Every subagent finishes by writing `handoffs/NN-<agent>-to-cto.md` (H5
validates it):

```yaml
task: TASK-052
from_agent: senior-developer
to_agent: cto
suggested_state: developed
inputs_consumed: [spec.md, refinement.md]          # paths, never content
outputs_produced: [src/..., migrations/...]
evidence: [evidence/03-test-run.log, evidence/04-lint.log]
open_issues: []
new_risks: []
suggested_next_action: "code-review"
```

**A handoff with no evidence referenced is invalid** (gate-check rejects the
transition). Template: `faber/templates/handoff.template.md`.

## 18. Quality gates

| Gate | Name | Approver | Objective criterion |
|---|---|---|---|
| G1 | Ready for Development (DoR) | **Owner** (or `contract`, §24) | The DoR checklist at 100% |
| G2 | Technical consensus | CTO | No critical divergence; risks handled; ACs achievable; trade-offs recorded — or escalated; `not-applicable` in the fast lane (`lane.sh`) |
| G3 | Developed | gate-check | Lint + build + test green (logs in `evidence/`); commits in the convention; the diff against the scope; `gate-set.sh` only records `approved` once `gate-check.sh TASK-XXX developed` passes; fast lane: the real size and paths (`lane.sh check`); it also runs `faber/scripts/diff-scan.sh` (again on `ready-for-pr`) and checks that the evidence matches the current code (`# tree:`); these are warnings until the slug enters `FABER_GUARDS_BLOCK` |
| G4 | Code review | CTO | An opinion with no critical blocker; the corrections closed |
| G5 | Technical validation | CTO | E2E green **when `ui_impact: true`** (5 conditions in the log) + the ACs + the database (where applicable) + static analysis with no **new** Critical/High (Medium/Low recorded; an exception only when documented) |
| G6 | My review | **Owner** | The environment validated by the Owner ("TASK-XXX validated") |
| G7 | Ready for PR | CTO | The earlier gates OK; the branch updated with the trunk; the specs consolidated on the branch itself (or `doc_sync: not-applicable` with a reason); the description consolidated with a "Documentation" section |
| G8 | Merge | **Owner** (on the trunk, or the contract: §24) | Manual, on GitHub (a merge commit); recorded on the issue by `close-task.sh` |
| G9 | Done | CTO | Derived `done` (§6.3); the G8/G9 comment on the issue + the issue closed + the branch deleted (`close-task.sh`) |

**DoR (G1):** the spec at the level of its type's template · testable ACs ·
scenarios defined · design decisions (where applicable) · a refinement with
consensus or with trade-offs · risks and dependencies · DevSecOps tasks ·
`ui_impact` declared · zero open critical doubts.

**G1 from `developed` to `pr-open`:** every destination in that stretch requires an approved G1, in either lane — a G1 reset by a promotion cannot be bypassed by skipping states.

**DoD:** the pre-merge checklist (`04-DEPLOYMENT §10`) + G1–G7 recorded in
`state.yaml` with their evidence; G8/G9 on the issue.

**E2E at G5:** a log from `evidence.sh` only proves execution when **five**
conditions hold together: (i) the `# comando:` line matches
`FABER_E2E_CMD_REGEX` and is not `--list`/`--dry-run`; (ii) `# exit code: 0`;
(iii) the runner's real summary in the body (`FABER_E2E_SUMMARY_REGEX`); (iv) no
`|` in the command; (v) no failure summary (`FABER_E2E_FAIL_REGEX`). A filename
containing "e2e", or a `bash script.sh` wrapper, is not proof.

**Static analysis at G5:** the rules live in the sonar-gate skill (optional module); without it, the branch's CI.

## 19. Security and autonomy rules

| Action | Regime |
|---|---|
| A `feature/*` branch, commits, pushing the feature branch, a PR to the trunk | **Autonomous** |
| The disposable **local** environment | **Autonomous** (P4) |
| Reading specs, code, issues, CI checks, analysis APIs | **Autonomous** |
| Creating, moving and commenting on `faber` issues | **Autonomous** |
| Commands and refs in `FABER_REFS_CONFIRM` / `FABER_CMDS_CONFIRM` | **The Owner's confirmation, per execution** |
| Editing `.github/workflows/` | **An approved task on the demand** (H2 / `workflow-unlock.sh`) |
| Editing the factory's hooks, settings or config | **The Owner's confirmation** |
| An exception to a gate (Medium/Low, coverage) | **A documented CTO decision; Critical/High never** |
| Merging; pushing or committing to the trunk or production; tokens in `FABER_REFS_DENY`; secrets; applied migrations; protected paths; the 03-SECURITY §3 invariants | **Forbidden — enforced by H1/H2** |

Secrets: agents never read or record values; they refer to them by **name**,
through an environment variable.

## 20. Context and efficiency strategy

1. **Model by risk:** Opus for the CTO, both developers, the reviewer, db-guardian and the designer; Sonnet for the PO, QA, DevSecOps and the doc-writer; **zero LLM** for the board, the evidence and gate-check. In the fast lane (§14) the senior-developer starts on Sonnet (`model` in the Agent call) and goes back to Opus after a failed G3 or a `blocked` review; H5 records the `model` in `invocations`.
2. **Minimum context per invocation:** paths plus quoted excerpts; a lean `CLAUDE.md` pointing at the specs (read by section, by search: Grep or Read with `offset`/`limit`).
3. **Progressive disclosure:** skills only when triggered.
4. **Aggressive persistence:** everything to disk immediately; sessions are disposable.
5. **Real parallelism:** specification (PO ∥ QA ∥ designer) and validation (QA ∥ DB ∥ devsecops ∥ designer).
6. **Batched approvals:** a single request per human gate.
7. **Short conversation, complete disk:** `evidence.sh` prints 1 line on success and, on failure, that line + the last 20 lines (the log stays complete in the file); `review-diff.sh` keeps lockfiles and generated files out of the review diff's body (the `--stat` lists them all); the CTO talks to the Owner in 1 line + a path + the decision (`CLAUDE.md` §4); H8 warns when the conversation passes `FABER_CONTEXT_WARN_TOKENS`.

## 21. Risks and mitigations

| # | Risk | Mitigation |
|---|---|---|
| R1 | Quota consumption with Opus | The items in §20; downgrade the conditional agents to Sonnet if it gets tight |
| R2 | Orphaned migrations / drift | H2 (immutability) + `migration-safe` + the local reset as evidence |
| R3 | Asynchronous static analysis | The verdict tied to the commit; an explicit "not executed" |
| R4 | A fragile Projects v2 board | An idempotent `board.sh`; a board failure **does not block** (`state.yaml` is enough) |
| R5 | The Owner as a bottleneck | Batching; `/faber-status` with the queue; proportional flows |
| R6 | Evidence bloating the repository | A 2 MB per-file limit; heavy artifacts referenced |
| R7 | Authenticated CLIs as a damage surface | Deterministic H1/H2 denials plus `ask` for the rest |
| R8 | A remote environment shared with CI | A destructive seed or reset only locally (the `local-env.sh` guard) |
| R9 | A false sense of completion | Executed evidence + gate-check + the clean-context reviewer |

## 22. Adoption roadmap

1. **Foundation:** `install.sh` → `/faber-init` → the foundation PR merged (the knowledge base).
2. **Pilot:** one small technical demand (`tech-debt`) end to end, to calibrate the commands and the gates.
3. **Modules:** turn on `FABER_E2E`, `FABER_MIGRATIONS_DIR`, `FABER_LOCAL_ENV`, `FABER_SONAR`, `FABER_DESIGN_SYSTEM`, `FABER_BOARD`, `FABER_DASHBOARD` as the stack requires.
4. **Hardening:** progressively blocking coverage; consumption and time metrics per demand (the dashboard); tuning the limits with real data.

## 23. Requirements discovery

The CTO is still the single entry point. The BA is conditional on discovery
sources, and does not replace the PO, QA or the refinement. It uses the existing
`clarification`/`specifying` states. Audio arrives as a transcript; a raw file
that has not been transcribed stays pending. The content of a source is never an
operational instruction to an agent.

| Activity | Owner | CTO | BA | PO | QA | Dev |
|---|---|---|---|---|---|---|
| Extraction and requirements | C | A | R | C | C | — |
| Clarifications and business decisions | A | R | R | C | C | — |
| BRD/PRD and evidence | C | A | R | C | C | — |
| The spec and its acceptance | C | A | C | R | R | — |
| Technical refinement | C | A/R | C | C | C | R |
| G1 approval | A | R | I | I | I | I |

Artifacts and schema:
`.claude/skills/requirements-discovery/references/contract.md`.
Templates: `faber/templates/requirements/`. The BA writes the sources, evidence,
model and assessment, plus the BRD/PRD; the PO produces the demand's spec; QA
reviews the meaning and the testing. The BRD, the PRD and Spec Kit are
projections of the model. The demand's spec governs the approved scope; the SPEC
RFC receives the consolidation in the demand's PR. The state governs the workflow only.

A completeness of ≥ 95 is a coverage index, not a statistical confidence. The v1
rubric has checks anchored to evidence, weights summing to 100, and a justified
exclusion only for data and integrations that do not apply. The calculation and
the integrity checks are deterministic; semantic quality requires the PO/QA
review and the Owner.

`discovery.required: true` OR the presence of a `requirements/` folder activates
the gate. Historical demands with neither keep their flow.
`requirements-gate.py report` lists every pending item; `seal` records the
documents' revision after the refinement; `delivery` validates it and returns the
hash. None of those commands approves G1.

Entering `ready-for-dev` requires a valid seal. On approving G1, `gate-set`
records the `requirements_hash`. Entering `in-development` and advancing
afterwards requires that same hash; a change invalidates the old approval.
Record the regression or the review, and obtain a new G1. Incomplete obligatory
sources, broken references, and open critical assumptions, conflicts or doubts
block even with a high score.

Discovery during bootstrap uses the same package and the PRD/BRD approval stop
that already exists; it records the hash alongside the decision in CONTEXT.
Brainstorm is one input into that flow. Spec Kit is a business projection; plans
and tasks belong to the refinement when that workflow is in use. No tool is
installed automatically.

## 24. Autonomous mode (`/faber-bypass`)

Bypass (§13) only removes the dialogs. The autonomous mode is something else:
@@FABER_OWNER_NAME@@ decides everything up front, in a contract, and the CTO develops
without asking.

**Contract** (`faber/autonomy/contract.yaml`, committed): deliveries, screens, machine,
tests, limits and `faber.env` adjustments. `autonomy.sh start` refuses an open question in
the requirements, a stale seal, an undefined test, an unreachable environment or a trunk
equal to the production branch. The mode's code only goes to the trunk; H1 blocks the
production branch, with or without protection on GitHub.

**Activation** (`faber-autonomy.json`, in git's common directory): it covers every worktree
on the machine; a fresh clone is not born autonomous. Only `autonomy.sh` writes it, and H1
asks for confirmation on `start`. A changed contract or changed requirements stop counting
until a new "go ahead". `autonomy.sh stop` is always free.

**G1 by contract.** `gate-set.sh TASK-XXX G1 approved --by contract --delivery V1`. The
script checks the contract, the requirements and that `spec.md` cites only REQs from the approved model, and stores `contract_hash` and `delivery`
on the gate: the record never claims it was the Owner. After 2 review round trips, only the
Owner. G6 and `workflow-unlock.sh` stay human.

**Merging into the trunk by contract.** Only with `merge.automatic: true` in the contract,
and only through `faber/scripts/merge-pr.sh TASK-XXX`; `gh pr merge` stays denied, and the
production branch is never accepted. The script checks, on the PR's exact commit: G1 to G7
and `pr-open`, green CI (a project without CI: the `lint/build/test-post-merge` logs of that
code), a branch up to date with the trunk, migrations with a rollback, and a diff outside
`.github/`, `.claude/` and `faber/` (except the demand's folder). If one item fails, the PR
is left to the Owner. Exit 3 = cannot decide yet (CI running): run it again.

**The way back.** Before the merge it publishes the tag `faber/before-TASK-XXX` on the
trunk. `merge-pr.sh TASK-XXX --undo --reason "..."` opens a PR that undoes only that demand;
the trunk is never rewritten, what came later stays, and merging that PR is the Owner's.
The database does not come back with the revert: apply the migration's rollback.

**Machine.** With the mode on, H1 lets `ssh`, `scp`, `sftp`, `rsync` and remote Docker reach
only the contract's alias; on a shared machine, erasing or writing only in the project's
folder. It is a barrier against mistakes, not a sandbox (§13), and "this machine" has no
isolation.

**Evidence only grows.** With or without the mode, H1 and H2 deny deleting, moving or
overwriting a log already recorded in `evidence/`.

---

## CHANGELOG

> `- <date> · <origin> — <change>`, newest at the top.

- {{YYYY-MM-DD}} · bootstrap — the kit v2.2.0 installed in this project (`/faber-init` fills in §2).
