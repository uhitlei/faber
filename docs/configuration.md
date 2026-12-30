# Configuration — `faber/config/faber.env` and the optional modules

There is exactly **one** configuration file, `faber/config/faber.env`. Scripts
read it at runtime through `faber/scripts/lib/config.sh`, and hooks through
`.claude/hooks/faber_config.py`.

Agent and command prose is a different matter: `install.sh` renders the
`@@FABER_*@@` placeholders **once**, at install time. If you change the owner
or the branches later, edit the `.env` **and** grep `.claude/` and `CLAUDE.md`
for the old values.

Without this file, nothing runs. `faber_require_install` fails loudly rather
than falling back to defaults, because a factory operating on someone else's
configuration would approve gates it has no business approving.

> **Português:** [pt-BR/PERSONALIZACAO.md](pt-BR/PERSONALIZACAO.md)

## Core keys

| Key | Effect |
|---|---|
| `FABER_OWNER` / `FABER_OWNER_NAME` | who approves G1/G6/G8 (`gate-set --by <slug>`); also lands in `_schema.owner` of `state.template.yaml` |
| `FABER_TRUNK` / `FABER_MAIN` | the branches H1 protects; the base of every task; the target of every PR |
| `FABER_INTERACTION` | `gates` (stops only at G1/G6/G8 and critical doubts) or `step-by-step` |
| `FABER_BYPASS` | `on` (default): in a `bypassPermissions` session H1/H2 never open a confirmation dialog — confirmations go through or become a deny; only G1/G6/G8 still ask. To develop without the G1 question, use the contract in `/faber-bypass` (ARCHITECTURE §24). `off`: the hooks ignore the session's mode |
| `FABER_WORKTREES` | `on` puts each task in `.claude/worktrees/TASK-XXX` |
| `FABER_GH` / `FABER_GH_REPO` | GitHub issues as task IDs; `off` uses a local counter |
| `FABER_BOARD` / `FABER_GH_PROJECT_TITLE` | Projects v2 sync (the Status field's options are the 9 columns of §6.1) |
| `FABER_SPECS_DIR` | the canonical specs folder |
| `FABER_CMD_LINT` / `_BUILD` / `_TEST` | G3 demands executed evidence from all three |
| `FABER_LANG` | the language the factory *writes* in — specs, issues, handoffs, gate messages. Default `pt-BR` |
| `FABER_SECRET_FILES` | H2 denies editing these; H1 asks for confirmation on shell writes to them |
| `FABER_PROTECTED_PATHS` | paths or prefixes no agent may edit (generated files, snapshots) |
| `FABER_REFS_DENY` | any command containing one of these tokens is **denied** (e.g. your production project ref) |
| `FABER_REFS_CONFIRM` | a command containing the token **asks for confirmation** (e.g. a staging ref); in a bypass session it goes through — move anything that must never run unattended to `FABER_REFS_DENY` |
| `FABER_CMDS_DENY` / `FABER_CMDS_CONFIRM` | regexes (separated by ` ;; `) for the dangerous commands of your stack |

## Optional modules

Each is off until you turn it on.

| Module | Keys | What it enables |
|---|---|---|
| **E2E** | `FABER_E2E=on`, `FABER_CMD_E2E`, `FABER_E2E_CMD_REGEX`, `_SUMMARY_REGEX`, `_FAIL_REGEX` | G5 requires an executed E2E run whenever `ui_impact: true` — five conditions checked in the log |
| **Database** | `FABER_MIGRATIONS_DIR`, `FABER_MIGRATION_CHECKS` | H2 (migration immutability), H3 (required statements), the `migration-safe` skill, the db-guardian agent |
| **Local environment** | `FABER_LOCAL_ENV=on`, `FABER_CMD_LOCAL_UP/STATUS/RESET/SEED/STOP` | the `local-env` skill (`local-env.sh`, with a guard that refuses non-local targets) |
| **Post-merge smoke** | `FABER_CMD_SMOKE` (empty = off) | `close-task.sh` runs it after the merge (G8) and reports the result in the output and the issue comment; nothing is committed; red only warns (the task still closes) |
| **Static analysis** | `FABER_SONAR=on` plus `install.sh --sonar on`, `FABER_SONAR_PROJECT_KEY` (plus `SONAR_TOKEN`/`SONAR_HOST_URL` in the environment or in `SONAR_ENV_FILE`) | the `sonar-gate` skill: `sonar-task.sh` publishes the mirror, `sonar-gate.sh` returns the verdict |
| **Design system** | `FABER_DESIGN_SYSTEM=on` | the `design-system-check` skill (hardcoded-colour grep, Tailwind-oriented). The `frontend-craft` skill and `ui-slop-check.sh` are core and need no key |
| **Dashboard** | `FABER_DASHBOARD=on` plus `install.sh --dashboard on` | `faber/dashboard/dashboard.sh` — a local Kanban with telemetry, bound to 127.0.0.1 |

## Context economy

What goes into the conversation is kept short; specs, handoffs and evidence
logs stay complete on disk.

| Key | Effect |
|---|---|
| `FABER_REVIEW_DIFF_EXCLUDE` | extra patterns `review-diff.sh` leaves out of the review diff, comma-separated (e.g. `*.pb.go,src/generated/**`). A pattern without `/` matches in any folder. The file still shows in the `--stat` and gets an `omitido do diff: <file> (+N −M)` line. Lockfiles, `*.min.js`, `*.min.css`, `*.map` and `*.snap` are always left out. Empty by default |
| `FABER_CONTEXT_WARN_TOKENS` | H8 (`Stop`) warns when the main conversation passes this many tokens, and again every 50k more, suggesting a new session and `/faber-resume`. It never blocks. Default `150000`; `0` turns it off |

`.claude/settings.json` also ships `"outputStyle": "Concise"` and
`"bashOutputMaxChars": 10000` (a longer Bash output becomes a preview and the
rest goes to a file). On a repository that already had a `settings.json`, the
installer adds them only if the keys are missing: your choice wins.

**Global plugins cost context in every session.** Each enabled plugin loads its
skills, agents and commands before the first answer. Measured on one machine:
12 global plugins = 39.6k tokens on the first answer; turned off in the project
= 22.7k. Turn off the ones a project does not use in its `.claude/settings.json`:
`"enabledPlugins": {"name@marketplace": false}`. `/faber:doctor` lists the ones
still on; the kit never turns anything off by itself.

**Ponytail users.** The Ponytail plugin injects its rules into every subagent
by default. `PONYTAIL_SUBAGENT_MATCHER` (an environment variable: a
case-insensitive regex tested against the subagent's `agent_type`) picks which
ones get them, e.g. `senior-developer|code-reviewer|product-owner|business-analyst`
to keep them on Faber's builders and off read-only search agents. The kit's
agents already carry the short Ponytail rules, with or without the plugin.

## Fast lane

A small, low-risk task can run with two subagents instead of eight (`ARCHITECTURE.md` §14):
the CTO proposes it with `faber/scripts/lane.sh TASK-XXX fast <files> --lines <N>`,
the script decides, and `transition.sh` measures the real diff from `developed`
to `pr-open`, promoting the task back to the full flow (G1 again) when it grows.
G1, G6 and G8 stay with the Owner; the clean-context review (G4) stays.

| Key | Effect |
|---|---|
| `FABER_FAST_MAX_FILES` | most files in the real diff, the task folder left out. Default `3`; `0` turns the fast lane off |
| `FABER_FAST_MAX_LINES` | most lines, added plus removed, tests included. Default `100` |
| `FABER_FAST_DENY_PATHS` | risky paths, comma-separated, lowercase: `x/` matches a prefix or a `/x/` folder, anything else is a glob on the path or the file name. Default `*auth*,*autentic*,*login*,*password*,*senha*,*credencia*,*crypt*,*permiss*,*payment*,*pagament*,*billing*,*cobran*,api/,routes/,*.sql,*.proto,*.graphql,openapi*,swagger*,Dockerfile*,docker-compose*,*.tf,infra/,deploy/,terraform/,k8s/,helm/,*secur*,*session*,*jwt*,*csrf*,*secret*,*token*,*cors*,routes.*,controllers/,*.d.ts,.gitlab-ci*,jenkinsfile,.circleci/,azure-pipelines*,bitbucket-pipelines*,.travis.yml,vercel.json,netlify.toml,serverless*`. It adds to a fixed list no key removes: `.github/`, `.claude/`, `faber/`, the global specs, `.env*`, `FABER_SECRET_FILES`, `FABER_PROTECTED_PATHS`, `FABER_MIGRATIONS_DIR`, the `migrations/`, `migrate/` and `alembic/versions/` folders, `schema.prisma`, and dependency manifests and lockfiles (`setup.py`, `setup.cfg`, `pubspec.*`, `podfile*`, `package.swift`, `package.resolved`, `mix.*`, `deno.*`, `.npmrc`, `.yarnrc*` included) |

Risk is judged by path only, never by the diff's content. An **empty**
`FABER_FAST_DENY_PATHS=""` falls back to the default list (`lib/config.sh` uses
`:=`): emptying the key does not drop it. To change it, write another list.
The defaults err both ways (`*auth*` also matches `author`).

To calibrate the limits, compare planned and real sizes of past tasks (from
the repository root):

```bash
python3 -c "import yaml,glob;[print(p,(yaml.safe_load(open(p)) or {}).get('lane_size')) for p in glob.glob('faber/tasks/*/state.yaml')]"
```

## Guards: a warning first, a block when you choose

New mechanical checks start as **warnings**. `FABER_GUARDS_BLOCK` (default
empty) lists, comma-separated, the slugs that already **block**; promoting one
is editing `faber.env` (H2 asks). An environment variable never loosens the
list: scripts and hooks read the value in `faber.env`.

| Slug | Where | What it catches |
|---|---|---|
| `secret`, `test-skip`, `test-removed`, `lint-suppress`, `debug-log`, `swallowed-error` | `diff-scan.sh` (G3 and `ready-for-pr`) | in the added lines: a secret (the value is never printed), a skipped test without `TASK-N`/`#N`/URL, fewer test declarations overall, a suppression without a reason, a forgotten debug log, an empty catch / `except: pass` |
| `lint-config`, `protected-path`, `guardrail-file` | `diff-scan.sh`; `lint-config` also H2 | a lint config that already existed (in H2, also an existing git hook); `FABER_PROTECTED_PATHS`, `FABER_SECRET_FILES`, an old migration, a workflow without unlock; `.claude/settings.json`, `.claude/hooks/*`, `faber.env`, the git hooks (`.husky/`, `.pre-commit-config.yaml`, `lefthook*`) |
| `diff-scan` | `gate-check.sh` | the scan could not run (it blocks if any diff slug is in the list) |
| `stale-evidence` | `gate-check.sh` | a lint/build/test log whose `# tree:` is not the code on disk now |
| `review-rounds` | `gate-check.sh`, entering `in-development` | the 3rd return from code-review/validation/my-review since the Owner last approved G1 (`gates.G1.at`); going to `blocked` and back does not reset it |
| `no-verify` | H1 | skipping the git hooks (`--no-verify`, `-n` on commit, `core.hooksPath`, `HUSKY=0`, `SKIP=`…; `git config core.hooksPath` with a value; `chmod -x`, `rm` or `mv` in `.husky/` or `.git/hooks/`) |

The scan reads the diff from the merge-base with the trunk to the tree on disk
(untracked files included; never `faber/tasks/` or `.claude/worktrees/`). Files
that match `FABER_REVIEW_DIFF_EXCLUDE` skip the content checks, not the path
ones. `review-diff.sh` puts the `aviso: <slug> <file>:<line> …` lines at the top
of the review diff on a `feature/TASK-N` branch.

Where a warning shows: `gate-check.sh` prints `AVISO[slug]: msg` before
`RESULTADO` (`BLOQUEIO: [slug] msg` with the slug in the list); `transition.sh`
appends `- <iso> TASK-N -> <state> AVISO[slug]: msg` to the task's `log.md`,
commits it with `state.yaml` and adds ` · avisos: slug,…` to the issue comment.
H1 and H2 let the action through, tell the model and append
`- <iso> AVISO[slug]: msg` (no `TASK -> state`) to the `log.md` of the
`feature/TASK-N` branch; with the slug in the list, H1 denies and H2 asks (denies in bypass).

`faber/scripts/diff-scan.sh --report` prints one line per slug,
`<slug> disparou=N persistiu=M`: N tasks whose `log.md` has the slug, M tasks
where it was still there at `-> ready-for-pr` (G6), i.e. delivered without a
fix. **Promote a slug once N ≥ 5 and M = 0.** Hook lines never count as
persisted: read them in the `log.md`.

## Adapting to another stack

1. Start from a preset in `profiles/` with `--profile`.
2. Point `FABER_CMD_*` at your real commands. G3 only accepts evidence of
   lint, build and test **actually executed**.
3. If your E2E runner is not Playwright, adjust all three regexes: the one that
   recognises the command, the one that recognises a green summary, and the one
   that recognises a failure.
4. With no database, leave `FABER_MIGRATIONS_DIR` empty — H3, `migration-safe`
   and db-guardian go inert.
5. List in `FABER_REFS_DENY` every identifier that shows up in commands
   aimed at production: project IDs, hostnames. This is the single most
   valuable rule in H1.
6. Run `bash .claude/hooks/test-h1-h2.sh` after changing any rule. It uses its
   own sandbox config, so add your own cases if you want the real tokens
   covered — without pasting secrets into the repository.

## What not to change

- The `TASK-` prefix, the 15 states, the 9 gates, the 10 task types, and the
  `§N` numbering of `faber/ARCHITECTURE.md`. Scripts, hooks, agents and commands
  all depend on them.
- The two invariants: *a handoff without evidence is invalid*, and *a human
  gate can only be approved by the owner*.
