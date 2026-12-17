---
name: evidence
description: Produces real, executed evidence (evidence/NN-*.log) for the factory's gates and handoffs — every validation command runs through faber/scripts/evidence.sh. Use whenever a command's result has to become evidence; narrated evidence is invalid.
---

# evidence — executed, never narrated

Source: `faber/ARCHITECTURE.md` §11 (the skill), §15 (anti "false claim of
execution"), §17 (a handoff with no evidence is invalid), R6 (2 MB).

## The golden rule

Evidence is the **file written by a real execution** — `gate-check.sh` inspects
the file, not your narrative. Output pasted from memory, an edited log, or one
created by hand, is invalid evidence.

## How to use it

```
faber/scripts/evidence.sh <TASK-XXX> <slug> -- <command> [args...]
```

- Compound commands (`cd`, `&&`, redirection): `... -- bash -c "cd web && @@FABER_CMD_LINT@@"`.
  No `| tail`: the log keeps everything, the output is already short, and the pipe
  swaps the command's exit code for `tail`'s
  (the exception: the E2E command `@@FABER_CMD_E2E@@` is called **directly**,
  with no pipe — see the `e2e-runner` skill)
- The command's exit code is **propagated** — chain on it:
  `evidence.sh TASK-XXX test-run -- @@FABER_CMD_TEST@@ && <next step>`
- `NN` increments by itself; the log lands in `evidence/NN-<slug>.log` with a
  header (command, start, end, duration, exit code) plus the full output.
- Output in the conversation: success (exit 0) = only the line
  `evidência: <log> (exit=0, Ns, N bytes)`; failure = that line + the last 20
  lines of the log. The rest is in the file: read it by search (Grep, or Read
  with `offset`/`limit`), never the whole log.

## Conventional slugs

`lint`, `build`, `test-run`, `e2e`, `repro`, `test-after`,
`db-validation` — descriptive and short. Gate G3 uses the most recent
`*lint*`/`*build*`/`*test*` log inside `evidence/` (gate-check) and ignores
`*repro*`: every run that fails on purpose (the bug reproduction, the
regression test before the fix) is recorded under the slug `repro`.

## Supplementary rules

1. **Tool unavailable** (service down, network out): run the command anyway
   through `evidence.sh` — the failure log IS the evidence of the
   unavailability. Declare "not executed" in the handoff; **never** infer a
   result.
2. **A log over 2 MB** (R6): the script warns you — do not commit it; leave the
   file out of the commit and **reference the path** (or the report's URL) in
   the handoff.
3. One command, one piece of evidence. Distinct validations (lint, build, test)
   produce distinct logs — never group them into one.
4. Handoffs reference the logs' paths under `evidence:` (§17); a handoff with no
   evidence referenced is rejected by gate-check.
