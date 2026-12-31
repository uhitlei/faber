---
description: Update an existing Faber installation to the version bundled with this plugin, preserving local configuration and task history. Use when the user asks to update or upgrade Faber, or runs /faber:update.
---

# /faber:update

Update the Faber installation in the current repository to the kit version
shipped with this plugin.

## 1. Refuse to update what was never installed

```bash
test -f faber/config/faber.env || { echo "Faber is not installed here"; }
```

If it is absent, do not "update" — that would silently install an unconfigured
factory. Point the user at `/faber:install` and stop.

## 2. Compare versions

```bash
ROOT="${CLAUDE_PLUGIN_ROOT:-}"
[ -n "$ROOT" ] && [ -f "$ROOT/VERSION" ] || \
  ROOT="$(find "$HOME/.claude/plugins" -maxdepth 4 -type d -name faber 2>/dev/null | while read -r d; do [ -f "$d/install.sh" ] && echo "$d" && break; done)"
echo "plugin ships: $(cat "$ROOT/VERSION")"
grep -m1 'kit_versao' faber/bootstrap/CONTEXT.md 2>/dev/null || echo "installed version unknown"
```

If they match, say so and stop. Do not rewrite files for nothing.

## 3. Require a clean tree and show the diff first

```bash
git status --porcelain
```

Refuse to proceed on a dirty tree — the user must commit or stash first, or
they cannot tell your changes from theirs.

Then show exactly what would change, without writing anything:

```bash
bash "$ROOT/install.sh" . --dry-run --yes
```

## 4. Update

Re-running the installer keeps identical files, lists differing ones and
leaves them alone. `--force` overwrites the kit's own files but **preserves**
`faber/config/faber.env`, `faber/bootstrap/CONTEXT.md` (only `kit_versao`
changes), `faber/tasks/` and the specs folder. Pass no identity flags: on a
reinstall the installer reads owner, branches, language, interaction mode and
validation commands from the existing `faber.env`.

```bash
bash "$ROOT/install.sh" . --yes --force
```

Optional modules (sonar, dashboard) are only updated when `FABER_SONAR` /
`FABER_DASHBOARD` are `on` in `faber.env`; files of a module that is off are
left untouched and can be deleted (as can `faber/scripts/monitor.py` and
`test-monitor.py` from older versions, and `faber/dashboard/` when
`FABER_DASHBOARD` is `off`). To turn a module on or off in an installed
project, edit `FABER_SONAR` / `FABER_DASHBOARD` in `faber.env` first: the
`--sonar`/`--dashboard` flags do not rewrite `faber.env`.

State clearly, before running it: `--force` discards any local edits the user
made to Faber's own agents, skills, commands or hooks. If they customised the
factory, list the files that differ and let them decide file by file instead.

## 5. Verify, then report

```bash
bash .claude/hooks/test-h1-h2.sh | tail -1
bash .claude/hooks/test-hooks-state.sh | tail -1
bash faber/scripts/test-gate-check.sh | tail -1
bash faber/scripts/test-single-pr.sh | tail -1
bash faber/scripts/test-autonomy.sh | tail -1
bash faber/scripts/test-ui-slop-check.sh | tail -1
git diff --stat
```

Report what changed, what was preserved, and whether the suites are green.
Tell the user to restart Claude Code so the updated commands and agents load.
