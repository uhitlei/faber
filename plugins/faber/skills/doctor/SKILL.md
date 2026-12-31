---
description: Diagnose a Faber installation in the current repository - what is present, what is missing, whether the guardrails actually fire. Use when the user asks whether Faber is installed, why a command or hook is not working, or runs /faber:doctor.
---

# /faber:doctor

Diagnose Faber in the repository the user has open. Report findings as facts
from commands you actually ran — never infer a component works because the
file exists.

## 1. Is it installed at all

```bash
test -f faber/config/faber.env && echo "installed" || echo "NOT installed"
```

If it is not installed, stop here and say so plainly: no Faber command,
script or hook operates in this tree, by design. Offer `/faber:install`.

## 2. Inventory against what the kit ships

```bash
echo "commands: $(ls .claude/commands/faber-*.md 2>/dev/null | wc -l) (expected 13)"
echo "agents:   $(ls .claude/agents/*.md 2>/dev/null | wc -l) (expected 9)"
echo "skills:   $(ls -d .claude/skills/*/ 2>/dev/null | wc -l) (expected 9; 10 with FABER_SONAR=on)"
echo "hooks:    $(ls .claude/hooks/h?-*.sh 2>/dev/null | wc -l) (expected 8)"
echo "scripts:  $(ls faber/scripts/*.sh faber/scripts/*.py 2>/dev/null | wc -l)"
```

## 3. Configuration actually in force

```bash
grep -E '^FABER_(PROJECT|OWNER|OWNER_NAME|TRUNK|MAIN|INTERACTION|GH|SPECS_DIR|LANG|CMD_LINT|CMD_BUILD|CMD_TEST|E2E|MIGRATIONS_DIR)=' faber/config/faber.env
```

Check the branches exist and the validation commands are real:

```bash
( . faber/config/faber.env
  git show-ref --verify --quiet "refs/heads/$FABER_TRUNK" && echo "trunk ok" || echo "trunk MISSING"
  git show-ref --verify --quiet "refs/heads/$FABER_MAIN"  && echo "main ok"  || echo "main MISSING" )
```

Subagents do not load `CLAUDE.md` (`omitClaudeMd: true`). Project rules kept
there, below the project-rules comment or in an inherited `## 9.`, reach only
the CTO:

```bash
awk '/^<!-- (Regras específicas do projeto|Project-specific rules)/{f=1;next} /^## 9\./{f=1;next} f&&NF{n++} END{print "CLAUDE.md project rules: " (n+0) " line(s)"}' CLAUDE.md
```

If the count is not 0, warn: the subagents do not read `CLAUDE.md`; copy these
rules to `08-AGENT-PLAYBOOK.md` §3 (or `06-CONVENTIONS.md`) in the specs folder.

Flag any `FABER_CMD_*` that still carries the installer's `# (script não
encontrado — ajuste)` marker: those gates would run a command that does not
exist.

## 4. Are the hooks registered and wired

```bash
python3 -c "import json;h=json.load(open('.claude/settings.json'))['hooks'];print('\n'.join(f'{k}: {len(v)}' for k,v in h.items()))"
grep -c 'CLAUDE_PROJECT_DIR' .claude/settings.json
```

Hooks are registered in `.claude/settings.json`, not in the plugin. If the
user merged Faber into a repo that already had hooks, confirm Faber's are
still present.

## 5. Do the guardrails actually fire

This is the only evidence that matters. Run the suites:

```bash
bash .claude/hooks/test-h1-h2.sh | tail -1
bash .claude/hooks/test-hooks-state.sh | tail -1
bash faber/scripts/test-gate-check.sh | tail -1
bash faber/scripts/test-single-pr.sh | tail -1
bash faber/scripts/test-autonomy.sh | tail -1
bash faber/scripts/test-ui-slop-check.sh | tail -1
```

Then prove H1 denies a push to the trunk in this specific repository:

```bash
( . faber/config/faber.env
  echo "{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git push origin $FABER_TRUNK\"},\"cwd\":\"$PWD\"}" \
    | bash .claude/hooks/h1-bash-guard.sh )
```

The output must carry `"permissionDecision": "deny"`. No output means H1 let
the push through.

## 6. Bootstrap and task state

```bash
head -12 faber/bootstrap/CONTEXT.md 2>/dev/null
ls -d faber/tasks/TASK-* 2>/dev/null | wc -l
```

If `status: pending`, the factory is installed but not bootstrapped — the
next step is `/faber-init`, not a task.

## 7. Global plugins that cost context

```bash
python3 -c '
import json, os
def on(p):
    try: return json.load(open(p)).get("enabledPlugins") or {}
    except Exception: return {}
proj = {}
for f in (".claude/settings.json", ".claude/settings.local.json"): proj.update(on(f))
left = sorted(k for k, v in on(os.path.expanduser("~/.claude/settings.json")).items()
              if v and proj.get(k) is not False and not k.startswith("faber@"))
print("global plugins on here: %d" % len(left)); [print("  " + k) for k in left]'
```

Every enabled plugin loads its skills, agents and commands into every session.
On one machine, 12 global plugins cost 39.6k tokens on the first answer; off in
the project, 22.7k. If the list is not empty, **suggest** turning off the ones
this project does not use, in `.claude/settings.json`:
`"enabledPlugins": {"name@marketplace": false}`. Do not change it yourself —
the user decides. If `ponytail@…` stays on, mention
`PONYTAIL_SUBAGENT_MATCHER`, which picks the subagents that receive its rules
(`docs/configuration.md`).

## 8. Report

One short table: component, expected, found, verdict. Then the specific next
action. If everything passes, say so in one line without hedging.
