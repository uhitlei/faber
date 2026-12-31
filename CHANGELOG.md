# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [2.2.0] — frontend agent, design review and automatic merge by contract

### Added
- **`frontend-developer` agent (Opus).** Builds the interface from `design.md`, after
  the `senior-developer` when there is backend work, and looks at the rendered screen
  on phone and desktop before delivering.
- **`frontend-craft` skill.** Visual direction, construction floor, review of the
  rendered screen (score from 0 to 32) and diagrams. Written for Faber after studying
  UI UX Pro Max, Taste Skill, Diagram Design, Impeccable and Frontend Design; none of
  them needs to be installed.
- **`faber/scripts/ui-slop-check.sh`.** Finds the fixed-form signs of a generic
  interface (gradient text, stock purple, letter-spaced caps labels, side stripes, emoji
  as icons, removed focus…). A deliberate choice is declared with
  `craft-exception: <reason>` and is always listed.
- `02-DESIGN-SYSTEM.md` §9, *Visual direction*: the project's own look, approved at G1.
- **Automatic merge into the trunk, phase 2 of `/faber-bypass`.** With
  `merge.automatic: true` in the contract, `faber/scripts/merge-pr.sh TASK-XXX` merges
  the PR into the trunk once G1 to G7, the CI, the branch and the diff are verified on the
  PR's exact commit, then runs `close-task.sh`. It refuses the production branch, a diff in
  `.github/`, `.claude/` or `faber/`, a migration without a rollback, and never uses
  `--admin`. `gh pr merge` stays denied. The merge commit and the issue say it was the
  contract, not the Owner.
- **The way back.** Each automatic merge is preceded by the tag `faber/before-TASK-XXX`,
  and `merge-pr.sh TASK-XXX --undo --reason "..."` opens a PR that reverts only that demand.

### Changed
- **`product-designer` now runs on Opus** and owns the visual direction; a new screen or
  a redesign brings a `design-preview.html` for the Owner to open before G1.

### Fixed
- **The designer's review never ran.** `product-designer` Mode 2 existed, but no command
  called it. `/faber-develop` now runs it in G5 when the `frontend-developer` worked on
  the task, and `rejected` makes G5 red.
- **The presentation was out of date.** Both decks, the two flow animations and their
  recordings now show the ten agents, the interface step, the designer in validation, the
  thirteen commands, the eight hooks and the current test counts.
- **H5 no longer writes into another task's folder.** On a `feature/TASK-N` branch it now
  reads only TASK-N's handoffs. It used to trust the file date and the transcript: after
  integrating the trunk, git rewrites the handoffs of already merged tasks with today's
  date, and the subagent cites their folders while solving conflicts, so H5 appended to
  their `log.md` and `state.yaml` and left the tree dirty. `open-pr.sh` and
  `close-task.sh` then refused to run.
- **An already recorded handoff writes nothing.** H5 used to append a "dedupe" line to
  `log.md` on every stop, which also dirtied the task itself after `pr-open`.

**Upgrading.** `h5-handoff-check.sh` changed: an existing installation needs
`install.sh --force` or a manual diff. A contract approved in 2.1.0 has no
`merge.automatic` and keeps the merge with the Owner. To turn it on, add the key and
give a new "go ahead" (`/faber-bypass`).

## [2.1.0] — autonomy contract, one PR per task, stricter guardrails

### Added
- **`/faber-bypass`: autonomy contract, phase 1.** The command settles every open
  point with the Owner (business, product, technical, screens, environment, tests,
  deliveries, accounts) and writes `faber/autonomy/contract.yaml`. New
  `faber/scripts/autonomy.sh check|start|stop|status`: `start` is the Owner's "go
  ahead" (H1 always asks) and refuses an open question of any severity, a stale
  requirements seal, a test type neither required nor waived with a reason, an
  unreachable machine or a trunk equal to the production branch. The mode never
  sends code to the production branch: H1 denies every push or merge to it, with
  or without branch protection on GitHub. With the mode on, G1 can be recorded
  `--by contract --delivery <delivery>`; the gate stores the contract's hash. A
  changed contract or changed requirements stop counting. G6, G8 and
  `workflow-unlock.sh` still belong to the Owner.
- **The mode only reaches the contract's machine.** With the contract active, H1
  denies `ssh`, `scp`, `sftp`, `rsync` and remote Docker to anything but the
  contract's SSH alias and, on a shared machine, destructive remote commands
  outside the project's folder; H1/H2 deny edits to the contract and `~/.ssh`.
- **Evidence only grows, in every mode.** H1 and H2 deny deleting, moving or
  overwriting a log already recorded under `evidence/`; new files are free.
- **H6 self-test at session start.** H6 runs four fixed decisions against the
  installed H1 and H2 (push to the trunk → deny, `git status` → pass, a new
  `state.yaml` by Write → deny, an ordinary Write → pass), passing the
  session's `permission_mode`; it is silent when all four hold and prints one
  line when one diverges. It also warns when `faber_config.py` does not import
  (the hooks then fall back to defaults and ignore `faber.env`). A hook that
  times out (a loaded machine) is not a failure. Cost: about +0.3 s per session
  start, and about 2 s on the first, cold run. H6 also checks that
  `.claude/settings.json` wires H1 (`h1-bash-guard.sh`) to `Bash` and H2
  (`h2-write-guard.sh`) to `Write` and `Edit` under `PreToolUse` (exact
  matcher or `*`); a missing wire, a missing or invalid file, or a wire only
  in `settings.local.json` is reported.
- `worktree.sh overlap <TASK>`: warns when another active task (local
  `feature/TASK-*` branches, not `done`/`cancelled`) changes the same files
  against the trunk; `transition.sh` calls it on entering `developed` and
  `ready-for-pr`. Never blocks.
- **Post-merge smoke.** New key `FABER_CMD_SMOKE` (empty = off):
  `close-task.sh` runs it after the merge and reports it in the output and the
  issue comment; nothing is committed. Red only warns: the task closes and the
  CTO proposes a `/faber-bug`.
- **Convention proposal.** When the task's `history` has a regression or
  `blocked`, the doc-writer proposes at most one one-line rule in
  `06-CONVENTIONS.md` (`(TASK-XXX)` at the end), in its own commit
  `docs(TASK-XXX): convention proposal`, and reports
  `convention-proposal:`; the CTO quotes it in the task's PR, whose merge by
  the Owner is the approval.
- PRD: a verifiable hypothesis in §4 (goals) and a "Depends on" column in the
  roadmap (§11), in the template, the guide and its checklist.
- **Mechanical guards, a warning first.** New `FABER_GUARDS_BLOCK` key (default
  empty): the comma-separated slugs that block; every other slug only warns,
  and an environment variable never loosens the list. New
  `faber/scripts/diff-scan.sh <TASK>` scans the diff from the merge-base with
  the trunk to the tree on disk (untracked files in, `faber/tasks/` out) for
  `secret` (the value is never printed), `test-skip`, `test-removed`,
  `lint-suppress`, `debug-log`, `swallowed-error`, `lint-config`,
  `protected-path` and `guardrail-file`; `gate-check.sh` runs it on
  `developed` and `ready-for-pr` (a scan that cannot run is `diff-scan`, and
  blocks if any diff slug is in the list) and `review-diff.sh` puts its lines
  at the top of the review diff. `evidence.sh` records `# tree:` (the code on
  disk) and G3 warns `stale-evidence` when a log belongs to other code;
  `review-rounds` warns on the 3rd return from review without approval. H1
  warns `no-verify` (`--no-verify`, `-n` on commit, `-c core.hooksPath=…` or
  `git config core.hooksPath <path>` (`--global` and `set` too; `--get`,
  `--unset` and no value stay free), `chmod -x`/`rm`/`mv` in `.husky/` or
  `.git/hooks/` (`chmod +x` stays free), `HUSKY=0`, `SKIP=`…) and H2
  `lint-config` (editing an existing lint config or git hook: `.husky/*`,
  `.pre-commit-config.yaml`, `lefthook*.yml`; creating one is free). Warnings go to the task's `log.md` and the issue
  comment; `diff-scan.sh --report` counts, per slug, the tasks where it fired
  and where it persisted to `ready-for-pr` (promote at 5 or more with 0).
- `evidence.sh` masks secrets (`diff-scan.sh --mask`) in the log, in the
  header's command and in the tail it prints: a key with a prefix or suffix
  (`AWS_SECRET_ACCESS_KEY=`, `DB_PASS=`, `SECRET_KEY_BASE=`, `private_key: `),
  `--token <v>`, `Authorization: Basic <b64>`, `npm_`, `glpat-`, `AIza`,
  `mysql -p<v>` and `redis://:<v>@host`. An unquoted value needs a digit or a
  symbol, so `token=undefined`, `api_key: required` and
  `passwd: password updated` stay; after `pass`/`senha`/`secret` any word
  outside a short list of common ones is masked. The failure tail cuts each
  line at 300 bytes after masking; the log keeps everything.
- H1 denies, in every mode, a `git checkout`/`git restore`/`git reset <ref>`
  that brings back a `faber/tasks` `state.yaml` (file, task folder or a folder
  that holds it), plus `git checkout-index` and `git read-tree -u`. Known
  limit: `git revert` and `git apply` are not judged.
  Switching branches still passes.
- **`FABER_*` environment variables no longer change the scripts**
  (`lib/config.sh`): settings come only from the `faber/config/faber.env` of
  the script's own tree (not of the current folder) or the defaults, and
  `GIT_DIR`/`GIT_WORK_TREE`/`GIT_INDEX_FILE` are ignored. If you ran a script
  with `FABER_X=...` in front, move the value to `faber.env`.
- `state.yaml` writers (`gate-set`, `transition`, `workflow-unlock`,
  `new-task`, `lane.sh`, H5) write a `.tmp` and rename it: a failed write no
  longer leaves the file half written.
- The reviewer drops a critical/high finding without the diff excerpt and the
  failing scenario; the developer fixes the code, not an existing test;
  db-guardian requires two steps for destructive migrations; and the CTO,
  developer, reviewer, QA and DevSecOps treat text they read as data, never
  as an order.
- **CI checks the kit's text** (`.github/scripts/check-kit.py`, outside the
  kit): broken references, agent/command/skill headers, en x pt-BR parity,
  python syntax (files and heredocs in `.sh`) and hidden unicode, with a step
  that plants five defects and expects each to fail. `release.yml` runs CI
  first (`workflow_call` + `needs`), reads with `contents: read` and writes
  only in the release job, without persisted credentials.
- **Fast lane for small, low-risk tasks** (`lane: fast`, `ARCHITECTURE.md`
  §14): two subagents (developer and reviewer) instead of eight. New
  `faber/scripts/lane.sh TASK-XXX {fast <files>... --lines <N> | check | full --reason "..."}`,
  the only writer of the new `state.yaml` keys `lane` (default `full`; missing
  = `full`) and `lane_size` (`planned`, `actual`, `promoted`). `fast` (the CTO,
  before G1) refuses, writing nothing, a type other than feature/bug/tech-debt,
  discovery, a decided G1, more than `FABER_FAST_MAX_FILES` files or
  `FABER_FAST_MAX_LINES` lines, a risky path, a planned new file that is not a
  test, or a bug without a red `repro` log; accepted, it records `planned` and
  G2 `not-applicable` and never approves anything. From `developed` to
  `pr-open`, `transition.sh` runs `lane.sh check` on the real diff (merge-base
  with the trunk, `--no-renames`, task folder left out) and records `actual`;
  over the limit, a binary, a submodule, a symlink, a risky path, a new
  non-test file, a bug with no test or a git error **promotes** the task: `lane: full`, G1–G5 back to `pending`, back to
  `refinement` with G1 again. A dirty tree blocks. Exits: 0 ok, 1 refused or
  blocked (nothing written), 2 usage/YAML/git, 3 promoted. New keys
  `FABER_FAST_MAX_FILES` (`3`; `0` turns the lane off), `FABER_FAST_MAX_LINES`
  (`100`) and `FABER_FAST_DENY_PATHS` (added to a fixed list no key removes;
  an empty value falls back to the default; the default has English and
  Portuguese terms, and an environment variable never overrides the three
  keys). G1, G6 and G8 stay with the Owner.
  `/faber-task` and `/faber-bug` propose it; `/faber-develop` runs the
  developer on Sonnet (`model: "sonnet"` in the Agent call, back to Opus after
  a failed G3 or a `blocked` review) and the CTO approves G5 with script
  evidence. 64 new end-to-end cases.
- H5 records `model` (the last `"model":"claude-…"` in the subagent's
  transcript, when there is one) and `lane` in each `invocations` entry, to
  audit which model ran.
- **Shorter conversations, same documents.** Specs, handoffs and evidence
  logs stay complete on disk; what changes is what reaches the conversation.
  - `.claude/settings.json` ships `"outputStyle": "Concise"` and
    `"bashOutputMaxChars": 10000` (a longer Bash output becomes a preview and
    the rest goes to a file). On a repository that already has a
    `settings.json`, the installer adds them only when the keys are missing.
  - The CTO constitution has one rule for talking to the Owner: one line with
    the result, the path with the details, and the decision with its options.
    The commands point to it instead of asking to present or summarise files.
  - Each subagent ends with a final reply of at most 120 words (verdict,
    handoff path, blocker); the detail stays in the handoff. Agents read by
    search (Grep, or Read with offset/limit) and each one lists the
    `ARCHITECTURE.md` sections it needs.
  - Short Ponytail rules in the agents and in `06-CONVENTIONS`: question each
    requirement, the smallest change that works, one minimal test per new
    logic, fix a bug at the cause after finding every caller, and never cut
    validation, security, accessibility or error handling.
- **`faber/scripts/review-diff.sh [BASE]`** (default `origin/<trunk>`): the
  `--stat` of every changed file, one `omitido do diff: <file> (+N −M)` line
  per lockfile or generated file, then the diff without them. Extra patterns go
  in the new `FABER_REVIEW_DIFF_EXCLUDE` key (comma-separated; empty by
  default). It runs from the repository root (from a subfolder too), names
  binary files as `(binário)` and accented names without escapes, and fails
  if the fetch of the default base fails instead of diffing against a stale
  one. `/faber-develop` and the code-reviewer use it through
  `evidence.sh TASK-XXX diff -- faber/scripts/review-diff.sh`.
- **H8 (`Stop`), expensive-conversation warning.** When the main conversation
  passes `FABER_CONTEXT_WARN_TOKENS` (new key, default `150000`; `0` turns it
  off) it shows a `systemMessage` suggesting a new session and
  `/faber-resume`, and again every 50k tokens more. It never blocks. The
  factory now has **8 hooks**; CI and `/faber:doctor` expect 8.
- `/faber:doctor` lists the global plugins still on in the project and
  suggests turning off the unused ones with `enabledPlugins` (measured: 12
  plugins = 39.6k tokens on the first answer, 22.7k with them off). The kit
  never turns anything off by itself. `docs/configuration.md` also covers
  `PONYTAIL_SUBAGENT_MATCHER`.
- **Bypass mode for the hooks** (`FABER_BYPASS`, default `on`). A hook's `ask`
  opens a dialog even when the session runs in `bypassPermissions`, so an
  unattended session stalled on every confirmation. H1/H2 now read
  `permission_mode`: in bypass, `FABER_REFS_CONFIRM`/`FABER_CMDS_CONFIRM` go
  through, while shell writes to protected paths, workflow edits without a
  `workflow_unlock` and edits to the factory's guardrails become a deny. Every
  deny is unchanged, and recording G1/G6/G8 as `approved` still asks — the
  session stops only at the human gates. `FABER_BYPASS=off` restores the old
  behaviour. 36 new hook cases (82 in total).
- **Project-specific guards live in `faber.env`, not in the hooks.** A project
  that relied on the passkey rule adds:
  `FABER_PROTECTED_PATHS="owner-passkeys.json,owner-audit.log"`
  `FABER_CMDS_DENY="\bowner[-:]passkey\b|\bowner-passkeys\.json\b|\bowner-audit\.log\b"`
- **SonarQube and the dashboard are optional packages**, in
  `plugins/faber/optional/{sonar,dashboard}/` with the kit's `shared/` and
  `lang/` tree. New `install.sh --sonar <on|off>` flag (default `off`, no
  question; a reinstall reads `FABER_SONAR`), next to `--dashboard`. Without
  them the project gets 9 skills and no `sonar-*` or `faber/dashboard`; with
  `--sonar on`, the `sonar-gate` skill makes it 10. Their suites run inside
  `test-e2e.sh`, on a real install with the module on.
- **Subagents no longer load `CLAUDE.md`** (`omitClaudeMd: true` in the 9
  agents): it is written for the CTO and went into every invocation. Project
  rules the agents must follow now live in `08-AGENT-PLAYBOOK.md §3` and
  `06-CONVENTIONS.md` (`/faber-init` and the spec-kit mode write them there).
  `/faber:doctor` warns when a project still keeps rules below the
  `CLAUDE.md` marker or in a `## 9.` section.
- **Engineering principles** in both READMEs: the harness-engineering ideas
  Faber applies (deterministic guardrails, orchestrator–workers, bounded
  retries, context engineering, evidence over claims, ratchet, hash-pinned
  approval and others), each with the mechanism and the file that implements it.
- **End-to-end test** `faber/scripts/test-e2e.sh` (195 cases, in CI on Linux
  and macOS). It installs the factory with the real `install.sh` into a
  throwaway repository and walks the real path: `new-task`, `gate-set`,
  `gate-check`, `transition`, `evidence.sh`, `local-env`, H5 and the repetition
  limit, H1, H2 and the optional modules, first with `FABER_GH=off` and then
  with `FABER_GH=on` and a fake `gh`. The other suites build `state.yaml` by hand,
  which is how writers and readers drifted apart unnoticed. It stays out of
  installed projects (it needs the Faber source).
- H1 keeps a list of who may read `faber/tasks/*/state.yaml`: a command that
  names it passes only if it is a reader (`cat`, `grep`, `sed -n`, `yq` without
  `-i`…), `git` or `faber/scripts/*`; anything else (`python`, `flock … sed -i`)
  and any redirection to it is denied in every mode. On a line that names it, a
  command fed by a variable, a glob, `{a,b}` or `xargs` is denied too (also
  under `faber/tasks/` after a `cd`); `sort -o`, `uniq in out` and a quoted
  redirection target count as writes. H2 denies direct edits that change any
  `state.yaml` key other than `ui_impact`, `discovery`, `pr` and `related_to`,
  and creating a `state.yaml` by hand: gates, state and history change only
  through `new-task.sh`, `transition.sh`, `gate-set.sh` and `workflow-unlock.sh`.
- H1 asks before `git reset --hard` and `git clean -f` (deny in bypass mode),
  and denies `git push --all`/`--mirror` and refspecs with `*`.
- `install.sh` writes a machine marker (`<!-- faber:claude-md -->`) in
  `CLAUDE.md` and runs `bash -n` on every installed script.

### Changed
- **One PR per task.** The documentation-only closing PR is gone.
  - In `/faber-pr` the doc-writer consolidates the specs on `feature/TASK-XXX`
    itself, after the trunk integration and before the PR. Entering `pr-open`
    requires its handoff, with evidence newer than the last entry into
    `ready-for-pr`/`developed`, or `doc_sync: not-applicable` with a reason
    (`open-pr.sh --no-docs`). The `pr` field is now optional.
  - New `open-pr.sh`: fetches the trunk, records `pr-open`, publishes the branch
    and only then creates the PR, so the merge carries `pr-open` to the trunk.
  - **`done` is derived**: the trunk copy of `state.yaml` in `pr-open` means the
    PR was merged. New `effective-state.sh` computes it (`--all` reads every task
    at once); `gate-check.sh`, `gate-set.sh`, `transition.sh`, `/faber-status`,
    `/faber-resume` and the dashboard use it. `transition.sh … done` is refused.
  - New `close-task.sh` (what `/faber-approve` G8 runs): checks the merged PR and
    the cleanup first, changing nothing if either fails; then runs the smoke,
    records G8/G9 on the issue, closes it, moves the board and calls
    `worktree.sh clean`. No commit and no push to the trunk.
    `worktree.sh clean --check` is the same check with no effect.
  - With `FABER_GH=off` both scripts work through git alone, with or without a
    remote: `open-pr.sh` prints `PR=manual` and leaves the PR or the merge commit
    to the Owner.
  - Fast lane: in `ready-for-pr`, documentation under `FABER_SPECS_DIR` (`.md`,
    `.mmd`, `.png`) no longer counts towards the size limit or the risky paths;
    it is the doc-writer's consolidation.
  - The merge must be "Create a merge commit": squash and rebase leave the
    branch's commits outside the trunk and `close-task.sh` refuses.
  - Existing installs: `/faber:update` brings the new scripts; the changed files
    need `install.sh --force` or a manual diff. A task already merged without
    `pr-open` on the trunk gets the recipe printed by `close-task.sh`.
- **The machine contract is English end to end.** `new-task.sh` writes
  `task`, `title`, `type`, `created_at`, `updated_at`; `gate-set.sh` writes
  `approver`, `at`, `evidence`, `note`; the gate-check messages, the board
  labels (`state:my-review`), the dashboard and the texts in both languages use
  the same names. There is no fallback for the old Portuguese keys:
  `gate-check` now blocks any top-level `state.yaml` key that is not in
  `state.template.yaml`.
- **G3 checks the logs, not their names.** For lint, build and test it takes
  the most recent log (highest `NN`, ignoring `repro`, `before`, `antes`) and
  requires the `evidence.sh` header with `# exit code: 0`. A hand-written log or
  a red one blocks, saying which file and how to regenerate it. The bug
  reproduction log is now `evidence.sh TASK-N repro -- <cmd>` in both languages.
- **H1 judges each command by its arguments, over a floor.** It splits the line
  into simple commands (also inside `$(...)`, backticks, `eval`, `{ ...; }` and
  a heredoc or `<<<` handed to a shell) and reads the argv:
  `git commit -m "docs: explains push to main"` passes; `git push origin ma"in"`,
  `git -C . push origin main`, `gh api -XPUT .../merge` and `gh pr` + line
  break + `merge` are denied. `git`/`gh` count in any position of a command
  (`strace`, `flock`, `setsid`, `find -exec`, `xargs`), every argument with a
  space that is not a message is read again as a command (`bash -c`, `su -c`,
  `watch '…'`, `env -S`, `C='git push --all'; $C`), and `gate-set`/
  `workflow-unlock` count in any argument (`bash -eo pipefail`, `.`, `source`).
  Then the v2.0.0 raw-text rules (plus `reset --hard`/`clean -f`) run as a
  floor, minus what is certainly not a command (a `-m`/`--title`/`--body`/
  `--reason` message of git/gh/`faber/scripts/*`, the `new-task.sh` title, the
  `board.sh comment` text, a heredoc body that becomes a git/gh message or a
  file the line does not run, a reader such as `echo`/`grep` at the top of the
  line, a command the argv already judged as git/gh): H1 is never more lenient
  than v2.0.0. `FABER_CMDS_DENY`/`FABER_CMDS_CONFIRM` skip messages and those
  heredoc bodies too. Unbalanced quotes or a shell reading commands from a pipe
  or `xargs` fall back to the raw text, where `--all`, `--mirror`, `+ref`,
  `:ref` and `*` are denied as well. Commit, merge and push check the branch
  where git runs (`cd <dir> &&`, `-C <dir>`; a directory that does not resolve,
  such as `cd "$X"`, also uses the session's branch), and a `checkout`/`switch`
  to any branch (`-t origin/main` counts as `main`, `checkout -` goes back) or a
  `worktree add <dir> <branch>` earlier in the same command counts only when
  linked by `&&`; after `;` or `||` the real branch counts too. A checkout with
  a file (`git checkout develop a.js`) does not switch branches. A push fed by
  `$B`, `${B:-main}`, `xargs` or `{}` is checked against the words of the whole
  line. `git push origin :`, `push.default=matching`, `-c alias.x=push`,
  `-c remote.origin.push=…` and `git config remote.*.push` count as a push. A
  shell write to an H2 path counts with the utility in any position
  (`flock … cp .env`, `find -exec rm`) and through `xargs`. Commands with
  thousands of git calls decide in about a second (the branch lookup is cached).
- H5 reads `inputs_consumed`, `from_agent` and `suggested_state` and records
  the input as `path@<8 hex of sha256>`: the third run with the same inputs and
  the same content blocks the next transition, while a new round after the
  review or the spec changed does not count. It only checks handoffs of the
  demands named in the subagent's transcript. A handoff without
  `inputs_consumed` is now invalid, and the block message points to
  `faber/templates/handoff.template.md`.
- Every H1/H2 deny ends with "do not work around it another way: record it as
  a pending item and move on" (the rule used to live only in `CLAUDE.md`).
- The agents' handoff instructions are one short paragraph that points to
  `handoff.template.md`; "Inviolable rules" became a short `## Rules`.
- H4 validates `git commit --amend` too.
- `gate-check`: `blocked` and `cancelled` no longer depend on the last
  handoff's evidence.
- `local-env.sh` reports `VERDICT=not-executed` and exits 3 when off or without
  a command, like the other scripts (it printed `NAO_EXECUTADO:` and exited 2).
- Output keys of `sonar-task.sh` and `sonar-token-check.sh` are English
  (`RESULT`, `NEXT`, English values); a project parsing the old
  `RESULTADO=`/`PROXIMO=` lines must update.
- A reinstall reads owner, branches, language, interaction and commands from
  the existing `faber.env`; `--force` no longer rewrites `faber.env`; without
  `--mode` it keeps `faber/bootstrap/CONTEXT.md` and only updates `kit_versao`.
- **`evidence.sh` prints less.** On success it prints only
  `evidência: <log> (exit=0, Ns, N bytes)`; on failure, that line plus the
  last 20 lines of the log (it used to print the first and last 3). The log
  file is unchanged: header, the whole output and `# exit code:`. Anything
  that parsed the old 3+3 lines must read the log instead.
- `gate-check` requires G1 on every destination from `developed` to
  `pr-open`, in every lane, so a reset G1 cannot be skipped by jumping states.
- `gate-set.sh G3 approved` exits 1, writing nothing, unless
  `gate-check.sh TASK-XXX developed` passes; it prints the BLOQUEIO lines.
- The H2 deny message names `faber/scripts/lane.sh (lane, lane_size)`
  among the scripts that write `state.yaml`.
- Test counts: hooks 963 (`test-h1-h2.sh`) + 97 (`test-hooks-state.sh`),
  gate-check 115, single-pr 60, autonomy 61, requirements 21 (1317 in the
  installed suites; Sonar adds 22 with `--sonar on`), plus 300 in the
  end-to-end test.
- **G3 matches a log by its exact slug or `<label>-`.** `NN-test.log`,
  `NN-test-run.log`, `NN-build-validation.log` and `NN-lint-post-merge.log`
  count; `NN-e2e-test.log`, `NN-rebuild-docs.log`, `NN-latest-smoke.log` and
  `NN-eslint-fix.log` no longer count as test, build or lint. A log named with
  another prefix (`fix-test`) is not read: G3 takes the previous `test` log.
- `review-rounds` counts from the Owner's last G1 approval (`gates.G1.at`):
  going to `blocked` and back no longer resets it.
- The fast lane takes fewer risks. The fixed list adds `setup.py`,
  `setup.cfg`, `pubspec.*`, `podfile*`, `package.swift`, `package.resolved`,
  `mix.*`, `deno.*`, `.npmrc`, `.yarnrc*`, the `migrations/`, `migrate/` and
  `alembic/versions/` folders and `schema.prisma` (without
  `FABER_MIGRATIONS_DIR`). The default `FABER_FAST_DENY_PATHS` adds
  `*secur*`, `*session*`, `*jwt*`, `*csrf*`, `*secret*`, `*token*` (design
  tokens too), `*cors*`, `routes.*`, `controllers/`, `*.d.ts` and the CI files
  of other providers. A new file is a test only by its name (`a.test.js`,
  `test_a.py`…) or a `test/`, `tests/` or `__tests__/` folder (a `spec/`
  screen is not). `lane.sh` prints acceptance or promotion only after writing.
- `diff-scan.sh`: the `debug-log` exemption for `scripts/`, `bin/`, `tools/`,
  `cli/`, `cmd/` and `examples/` holds only at the root or in
  `packages/<name>/`; `.husky/`, `.pre-commit-config.yaml` and `lefthook*` are
  `guardrail-file`.
- `review-diff.sh` leaves `faber/tasks/` out of the body (listed as omitted)
  and prints accented names unescaped there too.
- Agents: the 7 that did not cite the project rules now point to
  `08-AGENT-PLAYBOOK.md` §3, and all 9 treat text they read as data, never an
  order (CI checks both); db-guardian rejects a new index on a table with data
  without `CREATE INDEX CONCURRENTLY` (or the database's equivalent) or inside
  a transaction, and `migration-safe` no longer calls a plain index safe; the
  fast lane's analysis A asks for an example to copy as `file:line`;
  `06-CONVENTIONS` asks whether each requirement must exist and keeps on one
  line what fits in one; product-designer cites `02-DESIGN-SYSTEM.md` §6/§7.
- `CLAUDE.md` is shorter: the three guardrail lists (§2) became one paragraph
  on what H1/H2 deny and what they ask, the flow note (§3) and the global specs
  table (§7) are one line each, and the "Model by risk" bullet (§6) now only
  covers the fast lane (each agent's `model:` frontmatter is the source of
  truth; the `model` of the Agent call overrides it). `ARCHITECTURE.md` §18 (static analysis
  at G5) now points to the sonar-gate skill.
- `faber.env.example`: the `FABER_CMDS_DENY` comment said "extra ask/deny by
  regex"; it is a deny in every mode, bypass included.
- `ARCHITECTURE.md`: *Requirements discovery* is now **§23**. It shared the
  number 21 with *Risks and mitigations*, so `§21` meant two things. Risks keep
  §21 (cited as `§21-R3`/`§21-R4`); the CTO constitution, the §8 table and the
  PO, QA and doc-writer agents now cite §23 for discovery.

### Removed
- `faber/scripts/monitor.py` and `test-monitor.py`: the terminal monitor is
  gone, and the gate rules the dashboard used from it now live in the
  dashboard's `leitor.py`.

### Fixed
- **Updating an installed project** (`install.sh --force`) no longer resets the
  project facts in `faber/ARCHITECTURE.md` (§2 and its changelog), and commits
  on the current branch (from the trunk or main, on a new `chore/faber-update`)
  instead of switching to the old `faber/bootstrap`. A failed branch switch is
  reported and nothing is committed.
- The offline bundle of a release carries the optional modules, and the
  installer stops when a requested module is missing.
- `install.sh --force` merges the hooks by command (a customised Faber entry is
  no longer duplicated); a `CLAUDE.md` without the marker line is saved as
  `CLAUDE.md.bak-faber` (a dated name if that exists) with a warning; an
  explicit `--lang` that differs from `faber.env` updates only `FABER_LANG`,
  and the plan says so.
- `new-task.sh --issue` must be a positive integer, checked before any
  checkout or write; a corrupt `faber/tasks/.counter` gives a clear message
  and creates nothing.
- `install.sh --force` no longer drops what the project wrote: the rules below
  the marker line of `CLAUDE.md` (and the inherited section 9) are carried over,
  and an existing `.claude/settings.json` is merged, never replaced.
- **The commits made after the G8 merge were lost.** G8, G9, `done` and the
  smoke log were committed on `feature/TASK-XXX`, which never went back to the
  trunk, and `worktree.sh clean` then deleted that branch. Nothing is committed
  after the merge any more (see *One PR per task* under Changed). `clean`
  refuses (exit 2) when the remote or the local branch has a commit outside the
  trunk; it finds the worktree through a symlinked path (`pwd -P`).
- H1 no longer denies a glob that only reaches a task's `evidence/` or
  `handoffs/` (`ls faber/tasks/TASK-1/evidence*`); a glob with `../` is still
  denied.
- The READMEs linked the architecture at `plugins/faber/kit/faber/ARCHITECTURE.md`,
  which does not exist; they now point to the language pack's copy.
- The pt-BR `ARCHITECTURE.md` lagged behind the English one: it said kit
  1.0.0 and 8 skills, and its directory tree used old names (`transicao`,
  `nova-demanda`, `evidencia`, `demandas/`). It now matches the kit.
- H1 asks before `workflow-unlock.sh` grants an unlock (revoking stays free).
  Nothing stopped the agent from authorising its own workflow edits with
  `--by <owner>`; in bypass mode that would have left workflows unguarded.
- H1 no longer treats `2>/dev/null`, `>&2` or `2>&1` as a shell write, so reading
  a protected path with stderr silenced stops asking for confirmation.
- `new-task.sh` created demands with `task: TASK-000`, no title and type
  always `feature`, so `gate-check` blocked the very first transition.
- `gate-set.sh` recorded approvals under Portuguese keys and left
  `approver`/`at` empty, so `gate-check` rejected every approval as
  self-approval.
- G3 accepted lint, build and test logs that failed or were written by hand.
- The repetition limit never fired: H5 read keys the handoff does not have.
- `new-task.sh`, `transition.sh`, `gate-set.sh` and `workflow-unlock.sh` called
  `board.sh mover`/`comentar`, which do not exist; with `FABER_GH=on` no label
  moved and no comment was posted. `bootstrap-labels` created
  `state:minha-avaliacao` while `label` applied `state:my-review`.
- A transition blocked by `gate-check` ran `git checkout` on `state.yaml`,
  wiping what was not committed yet, such as the invocations H5 records: the
  repetition limit reset on every block, so the second attempt went through.
  It now restores only its own draft.
- `faber/tasks/.counter` (the local counter of `new-task.sh` with
  `FABER_GH=off`) was left untracked, so the next `new-task.sh --noworktrees`
  refused to run on a "dirty" tree. The installer now ignores it.
- Two `evidence.sh` calls in parallel (QA and DevSecOps in validation) could
  take the same `NN`. The number is now reserved under a `mkdir` lock.
  If `evidence.sh` is killed mid-command (the Bash timeout, Ctrl-C), it no
  longer leaves the reserved log empty, which G3 would read as a hand-made log.
  The same handoff `NN` from two different agents is not a collision either:
  the CTO no longer renumbers it.
- The `evidence.sh` examples piped into `| tail -50`, which swaps the
  command's exit code for `tail`'s; they no longer do.
- `evidence.sh` wrote a multi-line command as several header lines; a command
  could plant `# exit code: 0` before the real one. The command now takes one
  line.
- `install.sh` copied `faber/dashboard` even with `--dashboard off` (the
  `./faber/dashboard/*` filter never matched); the dashboard is now copied only
  with `--dashboard on`.
- `install.sh` broke under bash 3.2 when the repository had `.env.*` files, and
  a reinstall with `--lang en` treated Faber's own `CLAUDE.md` as a third-party
  file (it left `CLAUDE.md.bak-faber`).
- The doctor skill looked for old keys and used `grep -oP`, which macOS lacks.
- `worktree.sh` usage listed `abrir|fechar|limpar|listar`; the dashboard styled
  old state and status names and never showed "since"/"returns to" for a
  blocked demand.
- CI: the "strict guard" step passed for the wrong reason (it ran `gate-set.sh`
  with an invalid status); it now uses valid arguments and checks the message.
  `test-gate-check.sh` had a `sed` aimed at `aprovadores:` that matched nothing.

### Security
- Agents can no longer mark a human gate as approved by editing
  `faber/tasks/*/state.yaml` (Edit/Write or `sed -i`, redirection, `python`…):
  H1 and H2 now deny it in every mode.
- H1 no longer lets `git push --all`/`--mirror`, a quoted `ma"in"`, `gh api
  -XPUT .../merge` or a `gh pr` split across lines slip past the protected
  branch rules, a wrapper (`strace`, `flock`, `su -c`, `find -exec`) no longer
  hides them, and it no longer denies a commit message that merely mentions
  push. It prevents accidents and shortcuts, it is not a sandbox: a command
  built at run time gets through; branch protection on GitHub is the real guard.
- H1 reads `$'…'` quotes decoded (`\xHH`, `\NNN`, `\uHHHH` and the other bash
  escapes) in the argv, the redirection target and the raw text (judged both
  ways, so nothing denied before passes now).
- H1 denies a `find` rooted at `faber/`, `.`, `..`, `~`, `$PWD` or a folder
  holding `faber/tasks` or `.claude`, with a filter that can match
  `state.yaml`, when the file found goes to a writer: `-exec` with `sed -i`,
  `perl -i`, `mv`, `rm` or a shell, `cp`/`ln`/`install`/`rsync` with `{}` as
  the target, `-delete`, `| xargs` or a `while read` loop. Reading and copying
  out stay free (`-exec grep`, `xargs cat`, `-exec cp {} /tmp/bk/ \;`,
  `xargs -I{} cp {} /tmp/bk/`).
- **Known limits.** Only a `find`'s output triggers the `xargs` rule:
  `git ls-files | xargs sed -i` passes when the line does not name
  `state.yaml`. A quoted redirection target with a space is read up to the
  space. `find … -exec sh -c` and
  `| xargs sh -c` count as a write. A shell write to a lint
  config is seen only by `diff-scan.sh`, not by H1. Commits made after
  `pr-open` are not measured by `lane.sh check` (the Owner's G8 still is). A
  reinstall does not detect `FABER_MIGRATIONS_DIR` or other `FABER_*` keys
  again; the fixed migration folders in `lane.sh` cover the usual layouts.
  H2 and `gate-check` still stand behind H1.

**Upgrading.** Demands created by the old `new-task.sh` carry Portuguese keys
and `gate-check` blocks them: recreate them or rename the keys to the English
ones in `state.template.yaml`. Record the bug reproduction with
`evidence.sh TASK-N repro -- <cmd>` (slug `repro`, not the old name); G3 now
needs a green `evidence.sh` log (exit 0) for lint, build and test. Handoff
inputs are recorded in `invocations` as `path@<8 hex>`, so repetition counts
start over after the update. `state.yaml` is edited only through the scripts,
except `ui_impact`, `discovery`, `pr` and `related_to`.
Optional modules are updated only when `FABER_SONAR`/`FABER_DASHBOARD` is `on`
in `faber.env`; the installer never deletes your files, so `monitor.py`,
`test-monitor.py`, the `sonar-*` files of a module that is off and
`faber/dashboard/` when `FABER_DASHBOARD=off` stay behind, inert, and can be
deleted. To turn a module on or off, edit its key in `faber.env`: the
`--sonar`/`--dashboard` flags do not rewrite it. Rules you kept below the `CLAUDE.md` marker reach
only the CTO now: copy the ones the agents need to `08-AGENT-PLAYBOOK.md §3`.
If you installed a development build whose `faber.env` already has
`FABER_FAST_DENY_PATHS`, the reinstall keeps that old value: copy the new
default from `faber.env.example`.
Update the plugin, then run `/faber:update` in each project. From this version on,
logs already recorded under `evidence/` cannot be deleted, moved or overwritten by
the agent, even if you never use `/faber-bypass`: a script of yours that cleans
that folder through the agent will be denied.

## [2.0.0] — Faber

### Added
- Distribution as a **Claude Code plugin and marketplace**: `/plugin marketplace add uhitlei/faber`
  then `/plugin install faber@faber`, exposing `/faber:install`, `/faber:update`
  and `/faber:doctor`.
- `bootstrap.sh` — one-line install straight from GitHub, with the terminal
  reattached so the installer stays interactive when piped into bash.
- `INSTALL.md` / `INSTALL.pt-BR.md` — a procedure written to be executed
  literally, by a person or by an agent.
- **Strict install guard**: `faber_require_install` in `lib/config.sh` plus an
  inline guard in the four scripts that do not source it. No operational script
  runs in a tree without `faber/config/faber.env` — previously they fell back to
  defaults silently and could approve gates against the wrong configuration.
  `FABER_SKIP_INSTALL_CHECK=1` releases it for the sandboxed test suites.
- Continuous integration running all 170 test cases plus `claude plugin validate`.

### Changed
- Renamed from *Fábrica de Software com Agentes* to **Faber**. The whole public
  contract is now English: the `faber/` folder, script and template filenames,
  and the six bootstrap modes (`existing-repo`, `empty`).
- Configuration keys renamed: `FABER_PROJETO` → `FABER_PROJECT`,
  `FABER_OWNER_NOME` → `FABER_OWNER_NAME`, `FABER_INTERACAO` → `FABER_INTERACTION`,
  `FABER_ARQUIVOS_SECRETS` → `FABER_SECRET_FILES`,
  `FABER_PATHS_PROTEGIDOS` → `FABER_PROTECTED_PATHS`,
  `FABER_REFS_PROIBIDOS` → `FABER_REFS_DENY`,
  `FABER_REFS_CONFIRMAR` → `FABER_REFS_CONFIRM`,
  `FABER_CMDS_PROIBIDOS` → `FABER_CMDS_DENY`,
  `FABER_CMDS_CONFIRMAR` → `FABER_CMDS_CONFIRM`,
  `FABER_GH_PROJECT_TITULO` → `FABER_GH_PROJECT_TITLE`,
  `FABER_E2E_SUMARIO_REGEX` → `FABER_E2E_SUMMARY_REGEX`,
  `FABER_E2E_FALHA_REGEX` → `FABER_E2E_FAIL_REGEX`, and
  `FABER_IDIOMA` → `FABER_LANG`.
- Installer flags renamed: `--mode`, `--interaction`, `--project`,
  `--owner-name`, `--profile`, `--prd-guide`, `--force`, `--yes`. `--sim` stays
  as a hidden alias for `--yes`. The interaction value `passo-a-passo` is now
  `step-by-step`, and the `generico` profile is `generic`.
- The twelve commands are now prefixed: `/faber-init`, `/faber-task`,
  `/faber-develop`, `/faber-approve`, `/faber-validate`, `/faber-resume`,
  `/faber-status`, `/faber-bug`, `/faber-spike`, `/faber-incident`,
  `/faber-pr`, `/faber-discovery`.
- Task IDs are `TASK-<n>`; task folders live in `faber/tasks/`.
- `FABRICA_IDIOMA` is now `FABER_LANG` (default `pt-BR`) and drives the language
  of what the factory writes, independently of the interface language.

### Fixed
- `install.sh` no longer runs a stray command substitution: an unquoted heredoc
  contained backticks around the word `valores`, so every install printed
  `line 290: valores: command not found`. Present since 1.0.0.
- Nine scripts pointed at `../demandas` after the task folder moved; they now
  resolve `../tasks`.

### Bilingual

- The payload is split into `kit/shared` (code plus the machine contract, one
  copy) and `kit/lang/{en,pt-BR}` (the prose). `install.sh --lang` chooses the
  pack and wires `FABER_LANG`; the installer asks when neither is given.
- Both packs are fully translated: `CLAUDE.md`, the 12 commands, the 9 agents,
  the 10 skills, the 6 bootstrap playbooks, the 20 templates and
  `faber/ARCHITECTURE.md`.
- Artifact filenames are part of the shared contract and are English in both
  packs: `refinement.md`, `tasks.md`, `db-analysis.md`, `validation-g6.md`,
  `.counter`.

### Not done yet

- Comments and log messages inside `kit/shared` (the scripts, the hooks and the
  optional dashboard) are still Portuguese, as are the dashboard's internal
  identifiers. None of it is the public contract, and none of it reaches the
  user's repository as prose an agent reads.
- The `discovery` mode has never been validated against a real meeting. Its 21
  test cases run on synthetic fixtures.

## [1.1.0] — requirements discovery

### Added
- `business-analyst` agent, `requirements-discovery` and
  `requirements-readiness` skills, and the `/faber-discovery` command.
- `discovery` bootstrap mode for new products built from transcripts and notes.
- Readiness ≥ 95 with zero blockers is required before PO, QA and refinement,
  and G1 is bound to the requirements review.

## [1.0.0]

- First portable release of the factory: 9 agents, 12 commands, 10 skills,
  7 hooks, 9 gates, and the context-detecting installer.
