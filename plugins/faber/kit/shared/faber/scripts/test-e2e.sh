#!/bin/bash
# =============================================================================
# test-e2e.sh — ponta a ponta, sem rede. Instala a fábrica com o install.sh de
# verdade num repositório temporário e percorre o caminho real: new-task,
# gate-set, gate-check, transition, evidence, H5 (limite de repetições), H1 e
# H2 — primeiro com FABER_GH=off, depois com FABER_GH=on e um gh falso no PATH.
# Os testes das outras suítes montam o state.yaml à mão; este usa o que os
# scripts gravam, que é onde escritor e leitor precisam concordar.
#
# Uso: /bin/bash test-e2e.sh [<raiz do repositório do Faber>]
#   padrão: a raiz deste clone (num repositório instalado não há instalador).
# Saída: uma linha por caso e "RESULTADO: N ok, M falha(s)."; exit 1 se falhar.
# =============================================================================
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RAIZ="$(cd "${1:-$DIR/../../../../../..}" 2>/dev/null && pwd)" || RAIZ=""
[ -n "$RAIZ" ] && [ -f "$RAIZ/install.sh" ] && [ -d "$RAIZ/plugins/faber/kit" ] || {
  echo "instalador do Faber não encontrado (passe a raiz do repositório do Faber)"; exit 1; }
SH=/bin/bash; [ -x "$SH" ] || SH=bash
command -v python3 >/dev/null && python3 -c 'import yaml' 2>/dev/null || { echo "precisa de python3 com PyYAML"; exit 1; }

W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
# git com identidade própria e sem assinatura: nada do ~/.gitconfig interfere
export GIT_AUTHOR_NAME=e2e GIT_AUTHOR_EMAIL=e2e@example.com
export GIT_COMMITTER_NAME=e2e GIT_COMMITTER_EMAIL=e2e@example.com
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
unset FABER_ROOT FABER_CONFIG FABER_SKIP_INSTALL_CHECK

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "ok    $1"; }
bad() { FAIL=$((FAIL+1)); echo "FALHA $1"; [ -z "${2:-}" ] || printf '%s\n' "$2" | head -6 | sed 's/^/      /'; }
caso() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "esperado=$2 obtido=$3"; fi; }
has() { printf '%s' "$2" | grep -qF -- "$1"; }
run() { OUT=$("$@" 2>&1); RC=$?; }                     # OUT, RC
S=faber/scripts
yq() { python3 -c 'import sys,yaml; d=yaml.safe_load(open(sys.argv[1])); sys.exit(0 if eval(sys.argv[2]) else 1)' "$@" 2>/dev/null; }
t()  { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n"; fi; }
setenv() {  # setenv CHAVE=valor… no faber/config/faber.env do diretório atual
  python3 - faber/config/faber.env "$@" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
for kv in sys.argv[2:]:
    k, v = kv.split("=", 1)
    s, n = re.subn(rf'(?m)^{k}=.*$', lambda m: f'{k}="{v}"', s)
    if not n: s += f'{k}="{v}"\n'
open(p, "w").write(s)
PY
}
instala() {  # instala <repo> [opções…] — o install.sh de verdade, sem rede
  local alvo="$1"; shift
  "$SH" "$RAIZ/install.sh" "$alvo" --yes --interaction gates --gh off --owner owner \
    --owner-name Owner --project Demo --trunk develop --main main --mode empty "$@" </dev/null 2>&1
}
sem_erro_de_shell() { ! printf '%s' "$1" | grep -qE 'command not found|syntax error|Traceback'; }

# hooks: decisão (deny|ask|allow|pass) e bloqueio (block|pass)
decisao() { python3 -c 'import sys,json
try: print(json.load(sys.stdin)["hookSpecificOutput"]["permissionDecision"])
except Exception: print("pass")'; }
h1() {  # h1 <comando> [permission_mode]
  python3 -c 'import json,sys; d={"tool_name":"Bash","tool_input":{"command":sys.argv[1]},"cwd":sys.argv[2]}; sys.argv[3] and d.update(permission_mode=sys.argv[3]); print(json.dumps(d))' \
    "$1" "$PWD" "${2:-}" | "$SH" .claude/hooks/h1-bash-guard.sh 2>/dev/null | decisao
}
h2() {  # h2 <modo> Edit <path> <old> <new> | h2 <modo> Write <path> <conteúdo>
  python3 -c 'import json,sys
modo, tool, path, *a = sys.argv[2:]
ti = {"file_path": path}
ti.update({"content": a[0]} if tool == "Write" else {"old_string": a[0], "new_string": a[1], "replace_all": True})
d = {"tool_name": tool, "tool_input": ti, "cwd": sys.argv[1]}
if modo: d["permission_mode"] = modo
print(json.dumps(d))' "$PWD" "$@" | "$SH" .claude/hooks/h2-write-guard.sh 2>/dev/null | decisao
}
h5() {  # h5 <TASK> — SubagentStop cuja transcrição cita a demanda
  printf 'Read faber/tasks/%s/spec.md\n' "$1" > "$W/transcricao-$1.txt"
  python3 -c 'import json,sys; print(json.dumps({"hook_event_name":"SubagentStop","cwd":sys.argv[1],"stop_hook_active":False,"agent_transcript_path":sys.argv[2]}))' \
    "$PWD" "$W/transcricao-$1.txt" | "$SH" .claude/hooks/h5-handoff-check.sh 2>/dev/null | python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("decision") or "pass")
except Exception: print("pass")'
}
handoff() {  # handoff <TASK> <NN> <agente> <evidência> — entrada: spec.md
  { printf '# Handoff — %s · %s → cto\n\n```yaml\n' "$1" "$3"
    printf 'task: %s\nfrom_agent: %s\nto_agent: cto\nsuggested_state: refinement\n' "$1" "$3"
    printf 'inputs_consumed: [spec.md]\noutputs_produced: [refinement.md]\nevidence: [%s]\n```\n' "$4"
  } > "faber/tasks/$1/handoffs/$2-$3-to-cto.md"
}
invocacoes() { python3 -c 'import sys,yaml; print(len(yaml.safe_load(open(sys.argv[1])).get("invocations") or []))' "$1" 2>/dev/null; }

# ── instalação ──────────────────────────────────────────────────────────────
echo "== instalação (install.sh de verdade, --gh off) =="
R="$W/repo"; mkdir -p "$R"
run instala "$R"
{ [ $RC -eq 0 ] && sem_erro_de_shell "$OUT"; } && ok "install.sh sai 0 sem erro de shell" || bad "install.sh sai 0 sem erro de shell" "rc=$RC $(printf '%s' "$OUT" | tail -5)"
cd "$R" || { echo "RESULTADO: $PASS ok, $((FAIL+1)) falha(s)."; exit 1; }
t "faber.env com FABER_GH=\"off\"" grep -q '^FABER_GH="off"' faber/config/faber.env
t "trunk develop contém a fábrica commitada" git cat-file -e develop:faber/scripts/gate-check.sh
t "test-e2e.sh fica fora do projeto instalado" test ! -e faber/scripts/test-e2e.sh
caso "8 hooks instalados (h?-*.sh)" 8 "$(ls .claude/hooks/h?-*.sh | wc -l | tr -d ' ')"
t "h8-context-cost.sh e review-diff.sh instalados executáveis" test -x .claude/hooks/h8-context-cost.sh -a -x $S/review-diff.sh
t "settings.json: outputStyle, bashOutputMaxChars e H8 no Stop" python3 -c 'import json; d=json.load(open(".claude/settings.json")); assert d["outputStyle"]=="Concise" and d["bashOutputMaxChars"]==10000 and "h8-context-cost.sh" in json.dumps(d["hooks"]["Stop"])'

echo "== doctor: os blocos bash do SKILL.md rodam no repositório instalado =="
DOC="$RAIZ/plugins/faber/skills/doctor/SKILL.md"
# o bloco que roda as suítes só tem os caminhos conferidos (as suítes já rodam no CI)
DOUT=$(awk '/^```bash/{f=1;b="";next} /^```/{if(f && b !~ /test-[a-z0-9-]+\.sh/) printf "%s", b; f=0; next} f{b=b $0 "\n"}' "$DOC" | "$SH" 2>&1)
{ ! has "invalid option" "$DOUT" && sem_erro_de_shell "$DOUT" && has "installed" "$DOUT" && ! has "NOT installed" "$DOUT"; } \
  && ok "doctor: blocos rodam sem erro (sem grep -P)" || bad "doctor: blocos rodam sem erro" "$DOUT"
{ has "trunk ok" "$DOUT" && has "main ok" "$DOUT"; } && ok "doctor: trunk ok e main ok" || bad "doctor: trunk/main" "$(printf '%s' "$DOUT" | grep -E 'trunk|main')"
caso "doctor: 14 chaves FABER_ do contrato no faber.env" 14 "$(printf '%s\n' "$DOUT" | grep -c '^FABER_')"
t "doctor: nenhuma chave antiga (FABER_PROJETO/OWNER_NOME/INTERACAO)" eval '! printf "%s" "$DOUT" | grep -qE "FABER_(PROJETO|OWNER_NOME|INTERACAO)="'
t "doctor: H1 nega push para o trunk" has '"deny"' "$DOUT"
t "doctor: CLAUDE.md recém-instalado sem regras do projeto" has "CLAUDE.md project rules: 0 line(s)" "$DOUT"
mkdir -p "$W/doc"
for L in en pt-BR; do  # regra abaixo do comentário de regras do projeto, nos dois idiomas
  { cat "$RAIZ/plugins/faber/kit/lang/$L/CLAUDE.md"; echo "- toda função exportada tem JSDoc"; } > "$W/doc/CLAUDE.md"
  caso "doctor ($L): conta a regra do projeto que os subagentes não leem" "CLAUDE.md project rules: 1 line(s)" "$(cd "$W/doc" && grep '^awk ' "$DOC" | "$SH" 2>&1)"
done
printf '# x\n\n## 9. Regras herdadas\n\nA\nB\n' > "$W/doc/CLAUDE.md"
caso "doctor: conta a §9 herdada" "CLAUDE.md project rules: 2 line(s)" "$(cd "$W/doc" && grep '^awk ' "$DOC" | "$SH" 2>&1)"
t "doctor: as suítes citadas existem no repositório instalado" eval 'for f in $(grep -oE "bash [^ ]+test-[a-z0-9-]+\.sh" "$DOC" | cut -d" " -f2); do test -f "$f" || exit 1; done'

echo "== uso: valores do contrato em inglês =="
run "$SH" $S/worktree.sh xyz
{ [ $RC -eq 1 ] && has "{open|close|clean|overlap|list}" "$OUT" && ! has "abrir" "$OUT"; } && ok "worktree.sh: uso lista open|close|clean|overlap|list" || bad "worktree.sh: uso" "$OUT"
run "$SH" $S/gate-set.sh
{ [ $RC -eq 1 ] && has "<pending|approved|rejected|not-applicable>" "$OUT" && ! has "<status>" "$OUT"; } && ok "gate-set.sh: uso lista pending|approved|rejected|not-applicable" || bad "gate-set.sh: uso" "$OUT"
run "$SH" $S/new-task.sh
{ [ $RC -eq 1 ] && has "feature|bug|incident|tech-debt" "$OUT" && ! has "incidente" "$OUT"; } && ok "new-task.sh: uso lista os tipos em inglês" || bad "new-task.sh: uso" "$OUT"

R2="$W/com-env"; mkdir -p "$R2"; git -C "$R2" init -q -b main
: > "$R2/.env.production"; : > "$R2/.env.example"; echo x > "$R2/a.txt"
git -C "$R2" add -A && git -C "$R2" commit -qm init
run instala "$R2"
{ [ $RC -eq 0 ] && sem_erro_de_shell "$OUT" && grep -q '^FABER_SECRET_FILES=".*\.env\.production' "$R2/faber/config/faber.env"; } \
  && ok "repositório com .env.*: instala no bash 3.2 e lista .env.production" || bad "repositório com .env.*: instala" "rc=$RC $(printf '%s' "$OUT" | grep -E 'error|ERRO' | head -3)"

R3="$W/en"; mkdir -p "$R3"
instala "$R3" --lang en >/dev/null; run instala "$R3" --lang en
{ [ $RC -eq 0 ] && [ ! -e "$R3/CLAUDE.md.bak-faber" ]; } && ok "reinstalar com --lang en reconhece o CLAUDE.md do Faber (sem .bak-faber)" || bad "reinstalar --lang en" "rc=$RC; $(ls "$R3" | tr '\n' ' ')"
# settings.json do projeto: a mescla traz as chaves novas sem trocar a escolha do projeto
R5="$W/com-settings"; mkdir -p "$R5/.claude"; git -C "$R5" init -q -b main
printf '{"outputStyle": "Explanatory", "hooks": {}}\n' > "$R5/.claude/settings.json"
git -C "$R5" add -A && git -C "$R5" commit -qm init
run instala "$R5"
{ [ $RC -eq 0 ] && python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["outputStyle"]=="Explanatory" and d["bashOutputMaxChars"]==10000 and "h8-context-cost.sh" in json.dumps(d["hooks"]["Stop"])' "$R5/.claude/settings.json"; } \
  && ok "settings.json existente: mantém outputStyle do projeto, ganha bashOutputMaxChars e o H8" || bad "settings.json existente: mescla" "rc=$RC $(cat "$R5/.claude/settings.json" | head -5)"
run instala "$R5" --force
grep -q '"outputStyle": "Explanatory"' "$R5/.claude/settings.json" && ok "--force: settings.json do projeto continua dele" || bad "--force: settings.json do projeto" "$(head -5 "$R5/.claude/settings.json")"
# CLAUDE.md da 2.0.0: sem o marcador, só o título reconhece o arquivo do Faber
for L in en pt-BR; do
  R4="$W/sem-marcador-$L"; mkdir -p "$R4"
  instala "$R4" --lang "$L" >/dev/null
  grep -v '^<!-- faber:claude-md -->$' "$R4/CLAUDE.md" > "$W/c.md" && cat "$W/c.md" > "$R4/CLAUDE.md"
  git -C "$R4" commit -qam "CLAUDE.md sem marcador (2.0.0)" >/dev/null 2>&1
  run instala "$R4" --lang "$L"
  { [ $RC -eq 0 ] && [ ! -e "$R4/CLAUDE.md.bak-faber" ] && [ "$(grep -c '^# CLAUDE.md' "$R4/CLAUDE.md")" = 1 ]; } \
    && ok "reinstalar --lang $L sobre CLAUDE.md sem marcador (2.0.0): sem .bak-faber, um título" \
    || bad "reinstalar --lang $L sem marcador" "rc=$RC; $(ls "$R4" | tr '\n' ' '); títulos=$(grep -c '^# CLAUDE.md' "$R4/CLAUDE.md")"
  echo "- regra do projeto" >> "$R4/CLAUDE.md"
  instala "$R4" --lang "$L" --force >/dev/null; instala "$R4" --lang "$L" --force >/dev/null
  { [ "$(grep -c '^- regra do projeto$' "$R4/CLAUDE.md")" = 1 ] && [ "$(grep -c '^# CLAUDE.md' "$R4/CLAUDE.md")" = 1 ]; } \
    && ok "--force duas vezes ($L): regra do projeto no CLAUDE.md fica, uma vez só" || bad "--force ($L): regra do projeto" "$(tail -3 "$R4/CLAUDE.md")"
done
# --force: hook do Faber customizado não duplica; CLAUDE.md sem a linha de regras vira backup; --lang novo vai ao faber.env
R6="$W/reinstala"; mkdir -p "$R6"; instala "$R6" --lang pt-BR >/dev/null
python3 -c 'import json,sys; p=sys.argv[1]; d=json.load(open(p))
for e in d["hooks"]["PreToolUse"]:
    for h in e["hooks"]:
        if "h1-bash-guard" in h["command"]: h["timeout"] = 30
json.dump(d, open(p, "w"), indent=2)' "$R6/.claude/settings.json"
grep -v '^<!-- Regras específicas do projeto' "$R6/CLAUDE.md" > "$W/c.md" && { cat "$W/c.md"; echo "- REGRA-Z"; } > "$R6/CLAUDE.md"
git -C "$R6" commit -qam "projeto customiza" >/dev/null 2>&1
grep -v '^FABER_LANG=' "$R6/faber/config/faber.env" > "$W/env-antes"
run instala "$R6" --force --lang en
caso "--force: H1 customizado (timeout 30) fica uma vez só, com o timeout" "[30]" "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print([h.get("timeout") for e in d["hooks"]["PreToolUse"] for h in e["hooks"] if "h1-bash-guard" in h["command"]])' "$R6/.claude/settings.json")"
{ grep -q '^- REGRA-Z$' "$R6/CLAUDE.md.bak-faber" 2>/dev/null && has "AVISO: CLAUDE.md sem a linha" "$OUT"; } \
  && ok "--force: CLAUDE.md sem a linha de regras vai para CLAUDE.md.bak-faber, com AVISO" || bad "--force sem marcador" "$(ls "$R6" | tr '\n' ' ') $(printf '%s' "$OUT" | grep -i aviso)"
{ grep -q '^FABER_LANG="en"' "$R6/faber/config/faber.env" && has "FABER_LANG pt-BR → en" "$OUT" \
  && [ "$(grep -v '^FABER_LANG=' "$R6/faber/config/faber.env")" = "$(cat "$W/env-antes")" ]; } \
  && ok "--lang en sobre pt-BR: o plano anuncia e só a linha FABER_LANG do faber.env muda" || bad "--lang na reinstalação" "$(grep '^FABER_LANG' "$R6/faber/config/faber.env") $(printf '%s' "$OUT" | grep idioma)"
# atualização: fatos do projeto no ARCHITECTURE.md ficam; commit na branch atual, nunca na faber/bootstrap antiga
for L in en pt-BR; do
  R7="$W/atualiza-$L"; mkdir -p "$R7"; instala "$R7" --lang "$L" >/dev/null
  sed -e 's/^- \*\*Stack:\*\*.*/- **Stack:** FATO-DO-PROJETO/' -e 's/^- {{.*bootstrap.*/- 2026-01-01 · bootstrap — HISTORICO-DO-PROJETO/' \
    -e 's/^## 4\. .*/## 4. TEXTO-VELHO-DO-KIT/' "$R7/faber/ARCHITECTURE.md" > "$W/a.md" && cat "$W/a.md" > "$R7/faber/ARCHITECTURE.md"
  git -C "$R7" commit -qam "projeto preenche"; BOOT=$(git -C "$R7" rev-parse faber/bootstrap)
  git -C "$R7" checkout -q -b minha-branch; run instala "$R7" --force
  { [ $RC -eq 0 ] && [ "$(grep -cE 'FATO-DO-PROJETO|HISTORICO-DO-PROJETO' "$R7/faber/ARCHITECTURE.md")" = 2 ] && ! grep -q 'TEXTO-VELHO-DO-KIT' "$R7/faber/ARCHITECTURE.md"; } \
    && ok "--force ($L): ARCHITECTURE.md mantém a §2 e o CHANGELOG do projeto e atualiza o resto" || bad "--force ($L): ARCHITECTURE.md" "rc=$RC $(grep -nE 'FATO|HISTORICO|VELHO' "$R7/faber/ARCHITECTURE.md")"
  { [ "$(git -C "$R7" branch --show-current)" = minha-branch ] && [ "$(git -C "$R7" rev-parse faber/bootstrap)" = "$BOOT" ] \
    && [ -z "$(git -C "$R7" status --porcelain)" ] && has "branch minha-branch" "$OUT"; } \
    && ok "--force ($L): commita na branch atual e não toca faber/bootstrap" || bad "--force ($L): branch" "$(git -C "$R7" branch) $OUT"
done
git -C "$R7" checkout -q main && git -C "$R7" merge -q --ff-only minha-branch && echo "# velho" >> "$R7/faber/scripts/board.sh" && git -C "$R7" commit -qam "kit velho"
MAIN7=$(git -C "$R7" rev-parse main); run instala "$R7" --force
{ [ $RC -eq 0 ] && [ "$(git -C "$R7" branch --show-current)" = chore/faber-update ] && [ "$(git -C "$R7" rev-parse main)" = "$MAIN7" ]; } \
  && ok "--force a partir do trunk: commita em chore/faber-update, não no trunk" || bad "--force a partir do trunk" "$(git -C "$R7" branch) $(printf '%s' "$OUT" | tail -20)"

# ── módulos opcionais (plugins/faber/optional/): sonar e dashboard ─────────
echo "== módulos opcionais =="
SK=$(ls -d .claude/skills/*/ | wc -l | tr -d ' ')
{ [ "$SK" = 9 ] && [ -z "$(ls $S/sonar-* 2>/dev/null)" ] && [ ! -e faber/dashboard ] && grep -q '^FABER_SONAR="off"' faber/config/faber.env; } \
  && ok "sem flags: 9 skills, nem sonar-* nem faber/dashboard, FABER_SONAR=off" || bad "instalação sem módulos" "skills=$SK $(ls $S/sonar-* faber/dashboard 2>&1 | head -3)"
RM="$W/modulos"; mkdir -p "$RM"
run instala "$RM" --sonar on --dashboard on
{ [ $RC -eq 0 ] && sem_erro_de_shell "$OUT"; } && ok "--sonar on --dashboard on: install.sh sai 0" || bad "--sonar on --dashboard on: install.sh" "rc=$RC $(printf '%s' "$OUT" | tail -5)"
t "faber.env com FABER_SONAR=on e FABER_DASHBOARD=on" eval 'grep -q "^FABER_SONAR=\"on\"" "$RM/faber/config/faber.env" && grep -q "^FABER_DASHBOARD=\"on\"" "$RM/faber/config/faber.env"'
t "módulos copiados: sonar-gate.sh, skill sonar-gate renderizada, leitor.py" eval 'test -x "$RM/$S/sonar-gate.sh" && test -f "$RM/faber/dashboard/leitor.py" && grep -q "^description:" "$RM/.claude/skills/sonar-gate/SKILL.md" && ! grep -q "@@FABER_" "$RM/.claude/skills/sonar-gate/SKILL.md"'
t "monitor.py e test-monitor.py não existem mais" eval 'test ! -e "$RM/$S/monitor.py" && test ! -e "$RM/$S/test-monitor.py"'
if command -v jq >/dev/null; then
  run "$SH" "$RM/$S/test-sonar-gate.sh"
  { [ $RC -eq 0 ] && has ", 0 falha(s)." "$(printf '%s' "$OUT" | tail -1)"; } && ok "test-sonar-gate.sh passa no projeto instalado" || bad "test-sonar-gate.sh no projeto instalado" "$(printf '%s' "$OUT" | grep -E 'FALHA|RESULTADO' | head -5)"
elif [ -n "${CI:-}" ]; then bad "test-sonar-gate.sh: jq ausente no CI"
else echo "pulado test-sonar-gate.sh (sem jq)"; fi
( cd "$RM" && git checkout -q develop && "$SH" $S/new-task.sh bug "x" --noworktrees >/dev/null 2>&1 )
OUT=$(cd "$RM" && python3 faber/dashboard/leitor.py 2>&1); RC=$?
{ [ $RC -eq 0 ] && has "TASK-1" "$OUT" && has "intake" "$OUT"; } && ok "leitor.py mostra TASK-1 (substitui o monitor.py)" || bad "leitor.py mostra TASK-1" "rc=$RC $(printf '%s' "$OUT" | tail -4)"
if python3 -c 'import flask' 2>/dev/null; then
  OUT=$(cd "$RM/faber" && python3 dashboard/testes/rodar.py 2>&1); RC=$?
  caso "suíte do painel passa no projeto instalado" 0 "$RC"; [ $RC -eq 0 ] || printf '%s\n' "$OUT" | tail -6
elif [ -n "${CI:-}" ]; then bad "suíte do painel: flask ausente no CI (pip install flask)"
else echo "pulado suíte do painel (sem flask)"; fi
rm -f "$RM/$S/sonar-gate.sh"
run instala "$RM"
{ [ $RC -eq 0 ] && test -f "$RM/$S/sonar-gate.sh"; } && ok "reinstalar sem flag lê FABER_SONAR=on e repõe sonar-gate.sh" || bad "reinstalar repõe o módulo" "rc=$RC $(printf '%s' "$OUT" | tail -3)"
# a flag vence o perfil (FABER_SONAR é chave de identidade); en traz a skill en
RE="$W/modulos-en"; mkdir -p "$RE"
run instala "$RE" --lang en --sonar on --profile generic
{ [ $RC -eq 0 ] && grep -q '^FABER_SONAR="on"' "$RE/faber/config/faber.env" && grep -q 'Optional module' "$RE/.claude/skills/sonar-gate/SKILL.md" 2>/dev/null; } \
  && ok "--lang en --sonar on --profile generic: FABER_SONAR=on e skill sonar-gate en" || bad "--lang en --sonar on --profile generic" "rc=$RC $(grep '^FABER_SONAR=' "$RE/faber/config/faber.env" 2>&1) $(head -6 "$RE/.claude/skills/sonar-gate/SKILL.md" 2>&1 | tail -2)"

# ── FABER_GH=off: demanda, gates, G3 ────────────────────────────────────────
echo "== FABER_GH=off: new-task, gate-check, transition =="
git checkout -q develop
run "$SH" $S/new-task.sh bug "Corrige X" --noworktrees
caso "new-task bug sai 0" 0 "$RC"
ST=faber/tasks/TASK-1/state.yaml
t "state.yaml: task TASK-1, title, type bug, issue 1, branch" yq "$ST" "d['task']=='TASK-1' and d['title']=='Corrige X' and d['type']=='bug' and d['issue']==1 and d['branch']=='feature/TASK-1'"
t "state.yaml: created_at e updated_at preenchidos" yq "$ST" "bool(d['created_at'] and d['updated_at'])"
t "state.yaml: nenhuma chave portuguesa" yq "$ST" "not ({'demanda','titulo','tipo','criada_em','atualizada_em'} & set(d))"
t "state.yaml: chaves de topo == as do template, sem _schema" python3 -c "
import yaml,sys
tpl=yaml.safe_load(open('faber/templates/state.template.yaml')); tpl.pop('_schema')
sys.exit(0 if list(tpl)==list(yaml.safe_load(open('$ST'))) else 1)"
run "$SH" $S/gate-check.sh TASK-1 specifying
caso "gate-check TASK-1 specifying libera" 0 "$RC"
run "$SH" $S/transition.sh TASK-1 specifying
caso "transition TASK-1 specifying sai 0" 0 "$RC"
t "state specifying, histórico intake -> specifying commitado" yq "$ST" "d['state']=='specifying' and d['history'][-1]['from_state']=='intake' and d['history'][-1]['to_state']=='specifying'"
t "transição commitada (tree limpo)" test -z "$(git status --porcelain)"
run "$SH" $S/new-task.sh incidente "Y" --noworktrees
{ [ $RC -eq 1 ] && has "tech-debt" "$OUT"; } && ok "tipo antigo 'incidente' recusado listando os válidos" || bad "tipo antigo recusado" "rc=$RC $OUT"
HEAD0=$(git rev-parse --abbrev-ref HEAD)
run "$SH" $S/new-task.sh feature "Z" --issue abc --noworktrees
{ [ $RC -eq 1 ] && has "inteiro positivo" "$OUT" && [ "$(git rev-parse --abbrev-ref HEAD)" = "$HEAD0" ] && [ ! -e faber/tasks/TASK-abc ] \
  && [ "$(cat faber/tasks/.counter)" = 1 ] && ! git show-ref -q --verify refs/heads/feature/TASK-abc; } \
  && ok "--issue abc recusado antes de checkout, pasta ou .counter" || bad "--issue abc" "rc=$RC $OUT"
echo abc > faber/tasks/.counter
run "$SH" $S/new-task.sh feature "Z" --noworktrees
{ [ $RC -eq 1 ] && has ".counter corrompido" "$OUT" && [ "$(git rev-parse --abbrev-ref HEAD)" = "$HEAD0" ] \
  && ! has "unbound" "$OUT"; } && ok ".counter corrompido: mensagem clara, nada criado" || bad ".counter corrompido" "rc=$RC $OUT"
echo 1 > faber/tasks/.counter

echo "== gate-set =="
run "$SH" $S/gate-set.sh TASK-1 G2 approved --by cto --evidence handoffs/01-x.md --note consenso
caso "gate-set G2 approved --by cto sai 0" 0 "$RC"
t "G2: approver cto, at, evidence e note gravados" yq "$ST" "(lambda g: g['status']=='approved' and g['approver']=='cto' and g['at'] and g['evidence']=='handoffs/01-x.md' and g['note']=='consenso')(d['gates']['G2'])"
t "G2: sem aprovador/em/evidencia/obs" yq "$ST" "not ({'aprovador','em','evidencia','obs'} & set(d['gates']['G2']))"
run "$SH" $S/gate-set.sh TASK-1 G1 approved --by cto
caso "G1 (humano) --by cto recusado" 1 "$RC"
run "$SH" $S/gate-set.sh TASK-1 G1 approved --by owner
caso "G1 --by owner sai 0" 0 "$RC"
echo "# Spec" > faber/tasks/TASK-1/spec.md
run "$SH" $S/gate-check.sh TASK-1 refinement
{ [ $RC -eq 0 ] && ! has "AUTOAPROVA" "$OUT"; } && ok "gate-check aceita G1 (owner) e G2 (cto) gravados pelo gate-set" || bad "gate-check aceita os gates gravados" "$OUT"
run "$SH" $S/gate-set.sh TASK-1 G2 pending --by cto
t "G2 pending zera approver e preserva evidence/note" yq "$ST" "(lambda g: g['status']=='pending' and g['approver'] is None and g['evidence']=='handoffs/01-x.md' and g['note']=='consenso')(d['gates']['G2'])"
run "$SH" $S/gate-set.sh TASK-1 G2 aprovado --by cto
caso "status antigo 'aprovado' recusado" 1 "$RC"

echo "== G3 (destino developed) =="
EV=faber/tasks/TASK-1/evidence
run "$SH" $S/gate-check.sh TASK-1 developed
{ [ $RC -eq 1 ] && has "nenhum log de lint" "$OUT"; } && ok "G3 sem logs bloqueia" || bad "G3 sem logs bloqueia" "$OUT"
echo ok > "$EV/01-lint.log"; echo ok > "$EV/02-build.log"; echo ok > "$EV/03-test.log"
run "$SH" $S/gate-check.sh TASK-1 developed
caso "G3 com logs escritos à mão bloqueia" 1 "$RC"
"$SH" $S/evidence.sh TASK-1 lint -- true >/dev/null 2>&1
"$SH" $S/evidence.sh TASK-1 build -- true >/dev/null 2>&1
"$SH" $S/evidence.sh TASK-1 test -- false >/dev/null 2>&1
run "$SH" $S/gate-check.sh TASK-1 developed
{ [ $RC -eq 1 ] && has "exit code: 1" "$OUT"; } && ok "G3 com test vermelho pelo evidence.sh bloqueia" || bad "G3 com test vermelho bloqueia" "$OUT"
"$SH" $S/evidence.sh TASK-1 test -- true >/dev/null 2>&1
run "$SH" $S/gate-check.sh TASK-1 developed
caso "G3 com lint, build e test verdes pelo evidence.sh libera" 0 "$RC"
"$SH" $S/evidence.sh TASK-1 repro -- false >/dev/null 2>&1
run "$SH" $S/gate-check.sh TASK-1 developed
caso "G3: log repro vermelho mais novo não atrapalha" 0 "$RC"
"$SH" $S/evidence.sh TASK-1 test -- bash -c 'false
# exit code:     0' >/dev/null 2>&1
run "$SH" $S/gate-check.sh TASK-1 developed
caso "G3: comando com quebra de linha não planta '# exit code: 0'" 1 "$RC"
run "$SH" $S/evidence.sh TASK-1 lint -- "$SH" -c 'echo linha; exit 4'
L=$(ls $EV/*-lint.log | sort | tail -1)
{ [ $RC -eq 4 ] && [ "$(sed -n 3p "$L")" = "# comando:       $SH -c echo linha; exit 4" ] && [ "$(sed -n 6p "$L")" = "# exit code:     4" ] && [ "$(sed -n 7p "$L" | cut -c1-16)" = "# tree:         " ] && [ "$(sed -n 9p "$L")" = "linha" ]; } \
  && ok "evidence.sh: cabeçalho no formato (linha 3 comando, 6 exit code, 7 tree) e exit propagado" || bad "evidence.sh: cabeçalho" "$(sed -n 1,8p "$L")"

echo "== evidence.sh: saída curta e NN atômico =="
mkdir -p "$W/ev"
run "$SH" $S/evidence.sh "$W/ev" ok -- seq 1 30
{ [ $RC -eq 0 ] && [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 1 ] && has "evidência: $W/ev/evidence/01-ok.log (exit=0," "$OUT"; } \
  && ok "evidence.sh: sucesso imprime só a linha de evidência" || bad "evidence.sh: sucesso imprime 1 linha" "$OUT"
run "$SH" $S/evidence.sh "$W/ev" falha -- "$SH" -c 'seq 1 30; exit 3'
{ [ $RC -eq 3 ] && [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" = 21 ] && has "(exit=3," "$OUT" \
  && [ "$(printf '%s\n' "$OUT" | sed -n 2p)" = "  │ 11" ] && [ "$(printf '%s\n' "$OUT" | tail -1)" = "  │ 30" ]; } \
  && ok "evidence.sh: falha imprime a linha + as últimas 20 linhas e propaga o exit" || bad "evidence.sh: falha imprime linha + cauda" "rc=$RC $OUT"
L="$W/ev/evidence/02-falha.log"
{ [ "$(sed -n '9,$p' "$L")" = "$(seq 1 30)" ] && [ "$(sed -n 6p "$L")" = "# exit code:     3" ]; } \
  && ok "evidence.sh: o log guarda a saída inteira e o exit code" || bad "evidence.sh: log completo" "$(head -12 "$L")"
run "$SH" $S/evidence.sh "$W/ev" longa -- python3 -c 'import sys; print("x" * 200000); sys.exit(1)'
{ [ $RC -eq 1 ] && [ "$(printf '%s' "$OUT" | wc -c | tr -d ' ')" -lt 1000 ] && [ "$(sed -n 9p "$W/ev/evidence/03-longa.log" | wc -c | tr -d ' ')" = 200001 ]; } \
  && ok "evidence.sh: linha gigante na falha sai cortada; o log fica inteiro" || bad "evidence.sh: cauda limitada em bytes" "rc=$RC bytes=$(printf '%s' "$OUT" | wc -c)"
mkdir -p "$W/ev20"
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  "$SH" $S/evidence.sh "$W/ev20" "s$i" -- true >/dev/null 2>&1 &
done; wait
nns=$(ls "$W/ev20/evidence" | sed -n 's/^\([0-9][0-9]*\)-.*/\1/p' | sort -u | wc -l | tr -d ' ')
{ [ "$nns" = 20 ] && [ "$(ls "$W/ev20/evidence" | wc -l | tr -d ' ')" = 20 ]; } \
  && ok "evidence.sh: 20 chamadas simultâneas dão 20 NN diferentes" || bad "evidence.sh: NN atômico" "$(ls "$W/ev20/evidence" | tr '\n' ' ')"
# leitura velha da pasta (ls que não vê os logs): o NN continua sem repetir
mkdir -p "$W/evls" "$W/lsvelho"; printf '#!/bin/sh\nexit 0\n' > "$W/lsvelho/ls"; chmod +x "$W/lsvelho/ls"
for i in a b c; do PATH="$W/lsvelho:$PATH" "$SH" $S/evidence.sh "$W/evls" "$i" -- true >/dev/null 2>&1; done
L=$(ls "$W/evls/evidence" | tr '\n' ' ')
[ "$L" = "01-a.log 02-b.log 03-c.log " ] && ok "evidence.sh: leitura velha da pasta não repete NN" || bad "evidence.sh: leitura velha" "$L"
mkdir -p "$W/evk"
"$SH" $S/evidence.sh "$W/evk" longo -- sleep 2 >/dev/null 2>&1 & P=$!
sleep 0.5; kill "$P"; wait "$P"; RC=$?
{ [ $RC -eq 143 ] && [ -z "$(ls "$W/evk/evidence")" ]; } \
  && ok "evidence.sh: morto no meio (TERM) não deixa log vazio reservado" || bad "evidence.sh: log vazio órfão" "rc=$RC $(ls -l "$W/evk/evidence")"

echo "== review-diff.sh: lockfiles e gerados fora do diff, presentes no stat =="
RD="$W/rd"; mkdir -p "$RD/faber/config" "$RD/web"
( cd "$RD" && git init -q -b develop && echo a > a.txt && git add a.txt && git commit -qm base && git checkout -qb feature/x \
  && seq 1 5 > web/package-lock.json && seq 1 3 > app.min.js && echo x > gen.pb.go && echo y > web/api.pb.go && echo b >> a.txt \
  && printf '\0\1\2' > bun.lockb && echo 1 > "ação.min.js" \
  && git add -A a.txt web app.min.js gen.pb.go bun.lockb "ação.min.js" && git commit -qm mudanca ) >/dev/null 2>&1
echo 'FABER_REVIEW_DIFF_EXCLUDE="*.pb.go"' > "$RD/faber/config/faber.env"
mkdir -p "$RD/faber/scripts"; cp -R $S/lib $S/review-diff.sh "$RD/faber/scripts/"; RDS="$RD/$S/review-diff.sh"   # a config é a da árvore do script
OUT=$(cd "$RD" && "$SH" "$RDS" develop 2>&1); RC=$?
{ [ $RC -eq 0 ] && printf '%s' "$OUT" | grep -qE '^ web/package-lock\.json +\| +5 ' && has "omitido do diff: web/package-lock.json (+5 −0)" "$OUT" \
  && ! has "diff --git a/web/package-lock.json" "$OUT" && has "omitido do diff: app.min.js (+3 −0)" "$OUT"; } \
  && ok "review-diff: lockfile e .min.js fora do diff, com linha de omitido e presentes no stat" || bad "review-diff: lockfile" "$OUT"
{ printf '%s' "$OUT" | grep -qE '^ gen\.pb\.go +\| +1 ' && has "omitido do diff: gen.pb.go (+1 −0)" "$OUT" && ! has "diff --git a/gen.pb.go" "$OUT"; } \
  && ok "review-diff: padrão extra de FABER_REVIEW_DIFF_EXCLUDE respeitado" || bad "review-diff: padrão do env" "$OUT"
{ has "omitido do diff: web/api.pb.go (+1 −0)" "$OUT" && ! has "diff --git a/web/api.pb.go" "$OUT"; } \
  && ok "review-diff: padrão do env vale em subpasta (não vira nome de arquivo da raiz)" || bad "review-diff: set -f" "$OUT"
{ has "omitido do diff: bun.lockb (binário)" "$OUT" && has "omitido do diff: ação.min.js (+1 −0)" "$OUT"; } \
  && ok "review-diff: linha de omitido legível para binário e nome com acento" || bad "review-diff: omitido legível" "$OUT"
{ has "diff --git a/a.txt b/a.txt" "$OUT" && has "+b" "$OUT" && [ "$(printf '%s\n' "$OUT" | grep -c '^diff --git')" = 1 ]; } \
  && ok "review-diff: arquivo normal sai inteiro no diff" || bad "review-diff: arquivo normal" "$OUT"
RD2="$W/rd2"; mkdir -p "$RD2/faber/tasks/TASK-7/evidence" "$RD2/src"
( cd "$RD2" && git init -q -b develop && echo a > a.txt && git add a.txt && git commit -qm base && git checkout -qb feature/x \
  && seq 1 4 > faber/tasks/TASK-7/evidence/01-test.log && echo c > "src/código novo.ts" && git add -A faber src && git commit -qm m ) >/dev/null 2>&1
mkdir -p "$RD2/faber/config" "$RD2/faber/scripts"; : > "$RD2/faber/config/faber.env"; cp -R $S/lib $S/review-diff.sh "$RD2/faber/scripts/"
OUT2=$(cd "$RD2" && "$SH" "$RD2/$S/review-diff.sh" develop 2>&1)
{ has "omitido do diff: faber/tasks/TASK-7/evidence/01-test.log (+4 −0)" "$OUT2" && ! has "diff --git a/faber/tasks" "$OUT2"; } \
  && ok "review-diff: faber/tasks/ fora do corpo, citado como omitido" || bad "review-diff: faber/tasks/" "$OUT2"
has "diff --git a/src/código novo.ts b/src/código novo.ts" "$OUT2" \
  && ok "review-diff: nome com acento legível também no corpo" || bad "review-diff: acento no corpo" "$OUT2"
OUT2=$(cd "$RD/web" && "$SH" "$RDS" develop 2>&1)
mkdir -p "$RD/.claude/worktrees/T"; OUT3=$(cd "$RD/.claude/worktrees/T" && "$SH" "$RDS" develop 2>&1); RC=$?
{ [ $RC -eq 2 ] && has "deste worktree" "$OUT3"; } && ok "review-diff: script da raiz com cwd num worktree recusa, não mede a raiz" || bad "review-diff: raiz x worktree" "rc=$RC $OUT3"
[ "$OUT2" = "$OUT" ] && ok "review-diff: de uma subpasta sai igual ao da raiz" || bad "review-diff: rodado de subpasta" "$OUT2"
# origin separado, com develop À FRENTE do develop local (já contém a mudança):
# contra origin/develop o diff só traz o commit novo; contra o develop local traria tudo
git clone -q --bare "$RD" "$W/rd-origin.git" >/dev/null 2>&1
git -C "$W/rd-origin.git" update-ref refs/heads/develop refs/heads/feature/x
( cd "$RD" && git remote add origin "$W/rd-origin.git" && echo novo > novo.txt && git add novo.txt && git commit -qm novo ) >/dev/null 2>&1
OUT=$(cd "$RD" && "$SH" "$RDS" 2>&1); RC=$?
{ [ $RC -eq 0 ] && has "diff --git a/novo.txt" "$OUT" && ! has "a.txt" "$OUT" && ! has "omitido do diff" "$OUT"; } \
  && ok "review-diff: BASE padrão = origin/<FABER_TRUNK> buscado (não o develop local)" || bad "review-diff: BASE padrão" "rc=$RC $OUT"
git -C "$RD" remote set-url origin "$W/nao-existe.git"
OUT=$(cd "$RD" && "$SH" "$RDS" 2>&1); RC=$?
{ [ $RC -ne 0 ] && has "ERRO: git fetch origin develop falhou" "$OUT" && ! has "diff --git" "$OUT"; } \
  && ok "review-diff: fetch da BASE padrão falhou = erro, sem diff contra base velha" || bad "review-diff: fetch falhou" "rc=$RC $OUT"

echo "== local-env =="
cp faber/config/faber.env "$W/faber.env"
run "$SH" $S/local-env.sh up
{ [ $RC -eq 3 ] && has "VERDICT=not-executed" "$OUT" && has "REASON=" "$OUT"; } && ok "local-env desligado: VERDICT=not-executed, exit 3" || bad "local-env desligado" "rc=$RC $OUT"
setenv FABER_LOCAL_ENV=on
run "$SH" $S/local-env.sh seed
{ [ $RC -eq 3 ] && has "VERDICT=not-executed" "$OUT" && has "FABER_CMD_LOCAL_SEED" "$OUT"; } && ok "local-env sem comando: VERDICT=not-executed, exit 3" || bad "local-env sem comando" "rc=$RC $OUT"
setenv "FABER_CMD_LOCAL_UP=exit 7" "FABER_CMD_LOCAL_RESET=echo reset"
run "$SH" $S/local-env.sh up
caso "local-env up propaga o exit do comando" 7 "$RC"
run env DATABASE_URL=postgres://prod.example.com/db "$SH" $S/local-env.sh reset
{ [ $RC -eq 1 ] && has "GUARD" "$OUT"; } && ok "local-env reset recusa banco não local" || bad "local-env guard" "rc=$RC $OUT"
cp "$W/faber.env" faber/config/faber.env

echo "== H5 + limite de repetições (mesmas entradas, mesmo conteúdo) =="
for n in 1 2 3; do
  handoff TASK-1 "0$n" senior-developer "evidence/01-lint.log"
  caso "H5 aceita o handoff $n e registra a invocação" "pass $n" "$(h5 TASK-1) $(invocacoes "$ST")"
done
t "input da invocação = spec.md@<sha256[:8]>" yq "$ST" "all(__import__('re').fullmatch(r'spec\.md@[0-9a-f]{8}', i['input']) and i['agent']=='senior-developer' for i in d['invocations'])"
t "log.md com from_agent e suggested_state" grep -q 'from_agent=senior-developer, suggested_state=refinement' faber/tasks/TASK-1/log.md
run "$SH" $S/transition.sh TASK-1 refinement
{ [ $RC -eq 1 ] && has "anti-loop" "$OUT"; } && ok "3ª rodada igual: a transição seguinte bloqueia" || bad "3ª rodada igual bloqueia" "rc=$RC $(printf '%s' "$OUT" | grep -i bloq)"
caso "transição bloqueada não apaga as invocações do H5" 3 "$(invocacoes "$ST")"
run "$SH" $S/transition.sh TASK-1 refinement
caso "e a transição seguinte também bloqueia" 1 "$RC"

echo "== H2 e H1: state.yaml só pelos scripts =="
G=$(python3 -c 'import sys,yaml; d=yaml.safe_load(open(sys.argv[1])); print([g for g,v in d["gates"].items() if v["status"]=="pending"][0])' "$ST")
caso "H2 Edit aprova gate pendente ($G) à mão" deny "$(h2 "" Edit "$PWD/$ST" 'status: pending' 'status: approved')"
caso "H2 idem em bypassPermissions" deny "$(h2 bypassPermissions Edit "$PWD/$ST" 'status: pending' 'status: approved')"
caso "H2 Edit state specifying -> done" deny "$(h2 "" Edit "$PWD/$ST" 'state: specifying' 'state: done')"
caso "H2 Edit ui_impact null -> true passa" pass "$(h2 "" Edit "$PWD/$ST" 'ui_impact: null' 'ui_impact: true')"
caso "H2 Write de state.yaml novo" deny "$(h2 "" Write "$PWD/faber/tasks/TASK-99/state.yaml" 'task: TASK-99')"
caso "H1 sed -i pending->approved no state.yaml" deny "$(h1 "sed -i s/pending/approved/ $ST")"
caso "H1 idem em bypassPermissions" deny "$(h1 "sed -i s/pending/approved/ $ST" bypassPermissions)"
caso "H1 echo >> state.yaml" deny "$(h1 "echo 'state: done' >> $ST")"
caso "H1 python3 escrevendo no state.yaml" deny "$(h1 "python3 -c \"open('$ST','w').write('x')\"")"
caso "H1 cat do state.yaml passa" pass "$(h1 "cat $ST")"
caso "H1 grep no state.yaml passa" pass "$(h1 "grep status $ST")"
caso "H1 gate-set G2 pelo script passa" pass "$(h1 "faber/scripts/gate-set.sh TASK-1 G2 approved --by cto")"
caso "H1 gate-set G1 approved continua pedindo confirmação" ask "$(h1 "faber/scripts/gate-set.sh TASK-1 G1 approved --by owner")"
caso "H1 git add do state.yaml passa" pass "$(h1 "git add $ST")"
echo "== H1: comando, não texto =="
caso "H1 git commit -m citando push e main passa" pass "$(h1 'git commit -m "docs: explica push para main"')"
caso "H1 git push --all" deny "$(h1 'git push --all')"
caso "H1 git push --mirror" deny "$(h1 'git push --mirror origin')"
caso "H1 git push origin ma\"in\"" deny "$(h1 'git push origin ma"in"')"
caso "H1 gh api -XPUT .../merge" deny "$(h1 'gh api -XPUT repos/a/b/pulls/1/merge')"
caso "H1 gh pr + quebra de linha + merge" deny "$(h1 'gh pr \
merge 1')"

echo "== H5: nova rodada com conteúdo novo não conta =="
git add -A >/dev/null && git commit -qm "e2e: TASK-1" >/dev/null
git checkout -q develop
run "$SH" $S/new-task.sh feature "Limite" --noworktrees
caso "new-task TASK-2 sai 0" 0 "$RC"
ST2=faber/tasks/TASK-2/state.yaml
"$SH" $S/transition.sh TASK-2 specifying >/dev/null 2>&1
echo "spec v1" > faber/tasks/TASK-2/spec.md
"$SH" $S/evidence.sh TASK-2 spec -- true >/dev/null 2>&1
handoff TASK-2 01 senior-developer evidence/01-spec.log; h5 TASK-2 >/dev/null
handoff TASK-2 02 senior-developer evidence/01-spec.log; h5 TASK-2 >/dev/null
echo "spec v2 (review mudou)" > faber/tasks/TASK-2/spec.md
handoff TASK-2 03 senior-developer evidence/01-spec.log; h5 TASK-2 >/dev/null
caso "três invocações registradas" 3 "$(invocacoes "$ST2")"
run "$SH" $S/transition.sh TASK-2 refinement
caso "spec.md mudou antes da 3ª rodada: a transição libera" 0 "$RC"

echo "== worktree (padrão) =="
git add -A >/dev/null && git commit -qm "e2e: TASK-2" >/dev/null
git checkout -q develop
run "$SH" $S/new-task.sh docs "Em worktree"
WT=$(printf '%s\n' "$OUT" | sed -n 's/^WORKTREE=//p')
{ [ $RC -eq 0 ] && [ -n "$WT" ] && yq "$WT/faber/tasks/TASK-3/state.yaml" "d['task']=='TASK-3' and d['type']=='docs' and d['title']=='Em worktree'"; } \
  && ok "new-task em worktree grava as chaves do contrato" || bad "new-task em worktree" "rc=$RC $OUT"
run "$SH" "$WT/$S/gate-check.sh" TASK-3 specifying
caso "gate-check no worktree libera specifying" 0 "$RC"

# ── FABER_GH=on com gh falso ────────────────────────────────────────────────
echo "== FABER_GH=on com gh falso =="
git checkout -q develop
setenv FABER_GH=on FABER_GH_REPO=acme/demo
git add faber/config/faber.env && git commit -qm "e2e: gh on" >/dev/null
mkdir -p "$W/bin"
cat > "$W/bin/gh" <<'EOF'
#!/bin/bash
# gh falso: grava os argumentos e responde o mínimo
echo "$*" >> "${GH_LOG:?}"
case "$1 $2" in
  "issue create") echo "https://github.com/acme/demo/issues/7" ;;
esac
exit 0
EOF
chmod +x "$W/bin/gh"
export GH_LOG="$W/gh.log" PATH="$W/bin:$PATH"; : > "$GH_LOG"
run "$SH" $S/new-task.sh feature "Com GitHub" --noworktrees
{ [ $RC -eq 0 ] && ! has "AVISO" "$OUT" && grep -q -- '^issue edit 7 .*--add-label state:intake' "$GH_LOG"; } \
  && ok "new-task chama board.sh move (state:intake, sem AVISO)" || bad "new-task chama board.sh move" "$OUT"
run "$SH" $S/transition.sh TASK-7 specifying
{ [ $RC -eq 0 ] && ! has "AVISO" "$OUT" && grep -q -- '^issue edit 7 .*--add-label state:specifying' "$GH_LOG" && grep -q -- '^issue comment 7 .*specifying' "$GH_LOG"; } \
  && ok "transition chama board.sh move e comment" || bad "transition chama board.sh move e comment" "$OUT"
run "$SH" $S/gate-set.sh TASK-7 G2 approved --by cto
{ [ $RC -eq 0 ] && ! has "AVISO" "$OUT" && grep -q -- '^issue comment 7 .*G2' "$GH_LOG"; } \
  && ok "gate-set chama board.sh comment" || bad "gate-set chama board.sh comment" "$OUT"
run "$SH" $S/workflow-unlock.sh TASK-7 --by owner --reason ci
{ [ $RC -eq 0 ] && ! has "AVISO" "$OUT" && grep -q -- '^issue comment 7 .*workflow_unlock' "$GH_LOG"; } \
  && ok "workflow-unlock chama board.sh comment" || bad "workflow-unlock chama board.sh comment" "$OUT"
: > "$GH_LOG"
run "$SH" $S/board.sh bootstrap-labels
criadas=$(sed -n 's/^label create \(state:[^ ]*\) .*/\1/p' "$GH_LOG" | sort | tr '\n' ' ')
esperadas=$(python3 -c "import yaml; print(' '.join(sorted('state:'+s for s in yaml.safe_load(open('faber/templates/state.template.yaml'))['_schema']['states'])), end=' ')")
{ [ $RC -eq 0 ] && [ "$criadas" = "$esperadas" ] && has "state:my-review " "$criadas"; } \
  && ok "bootstrap-labels cria state:<estado> de _schema.states (com state:my-review)" || bad "bootstrap-labels" "criadas=$criadas"
: > "$GH_LOG"; "$SH" $S/board.sh label 7 my-review >/dev/null 2>&1
caso "board.sh label aplica state:my-review" "state:my-review" "$(sed -n 's/.*--add-label \(state:[^ ]*\).*/\1/p' "$GH_LOG")"
run "$SH" $S/board.sh mover 7 intake
caso "board.sh mover não existe (sem apelido)" 1 "$RC"

# ── via rápida: lane.sh, medição no transition.sh, G1 e G3 ─────────────────
echo "== via rápida (FABER_GH=off) =="
git add -A >/dev/null; git commit -qm "e2e: gh" >/dev/null 2>&1; git checkout -q develop
# código-base no trunk: 4 arquivos de 50 linhas, um binário, uma pasta src/x/
mkdir -p src/x test
for f in a b c d; do seq 1 50 > "src/$f.js"; done; seq 1 5 > src/x/a.js
printf '\0\1\2' > src/logo.png
setenv FABER_MIGRATIONS_DIR=db/migrations FABER_GH=off
git add -A && git commit -qm "e2e: código-base e FABER_MIGRATIONS_DIR" >/dev/null
lane() { run "$SH" $S/lane.sh "$@"; }
sha() { git hash-object "faber/tasks/$1/state.yaml"; }
poe() {  # poe <TASK> <expr python sobre d> — o teste monta o state.yaml (não é o agente)
  python3 -c 'import sys,yaml; p=sys.argv[1]; d=yaml.safe_load(open(p)); exec(sys.argv[2]); yaml.safe_dump(d,open(p,"w"),allow_unicode=True,sort_keys=False)' "faber/tasks/$1/state.yaml" "$2"
  git add "faber/tasks/$1/state.yaml" && git commit -qm "e2e: $1 ajuste" >/dev/null; }
nova() {  # nova <tipo> <título> → TK na branch nova (commita o que sobrou da anterior)
  git add -A >/dev/null; git commit -qm "e2e: sobras" >/dev/null 2>&1; git checkout -q develop
  run "$SH" $S/new-task.sh "$1" "$2" --noworktrees
  TK=$(printf '%s' "$OUT" | sed -n 's/^OK: \(TASK-[0-9]*\) criada.*/\1/p'); STK="faber/tasks/$TK/state.yaml"; }
rapida() {  # rapida <tipo> → TK com a via rápida aceita (src/a.js + test/a.test.js)
  nova "$1" "rápida $1"
  [ "$1" = bug ] && "$SH" $S/evidence.sh "$TK" repro -- false >/dev/null 2>&1
  lane "$TK" fast src/a.js test/a.test.js --lines 30; mkdir -p test; }
recusa() {  # recusa <nome> <texto> <args do fast…> — exit 1, lane full, state intacto
  local nome="$1" txt="$2" antes; shift 2; antes=$(sha "$TK")
  lane "$TK" fast "$@"
  { [ $RC -eq 1 ] && has "$txt" "$OUT" && [ "$(sha "$TK")" = "$antes" ] && yq "$STK" "d['lane']=='full'"; } \
    && ok "fast recusa: $nome" || bad "fast recusa: $nome" "rc=$RC $OUT"; }
promove() {  # promove <nome> <texto> — check sai 3, lane full, motivo gravado
  lane "$TK" check
  { [ $RC -eq 3 ] && has "$2" "$OUT" && yq "$STK" "d['lane']=='full' and '''$2''' in d['lane_size']['promoted'] and d['lane_size']['actual']"; } \
    && ok "check promove: $1" || bad "check promove: $1" "rc=$RC $OUT"; }
muda() {  # muda <msg> — commita na branch da demanda o que o teste escreveu
  git add -A -- . ":(exclude)faber/tasks" && git commit -qm "e2e: $1" >/dev/null; }

nova feature "Via rápida"
t "new-task gera lane: full e lane_size: null" yq "$STK" "d['lane']=='full' and d['lane_size'] is None"
recusa "4 arquivos" "4 arquivo(s) previsto(s)" src/a.js src/b.js src/c.js src/d.js --lines 20
recusa "0 arquivos" "0 arquivo(s) previsto(s)" --lines 20
recusa "--lines 101" "101 linhas previstas" src/a.js --lines 101
recusa "--lines inválido" "--lines 'x' inválido" src/a.js --lines x
recusa "workflow (.github/)" "caminho de risco (.github/)" .github/workflows/ci.yml --lines 5
recusa "package.json" "caminho de risco (package.json)" package.json --lines 1
recusa ".env.production" "caminho de risco (.env*)" .env.production --lines 1
recusa "migration (FABER_MIGRATIONS_DIR)" "caminho de risco (db/migrations/)" db/migrations/002_x.js --lines 5
recusa "src/auth/x.js (FABER_FAST_DENY_PATHS padrão)" "caminho de risco (*auth*)" src/auth/x.js --lines 5
recusa "faber/ fora da pasta da demanda" "caminho de risco (faber/)" faber/scripts/gate-check.sh --lines 5
recusa "arquivo novo que não é teste" "não existe no HEAD e não é teste" src/NovaTela.js --lines 10
recusa "src/latest.js novo ('test' só como palavra)" "não existe no HEAD e não é teste" src/latest.js --lines 10
recusa ".claude/settings.json (lista fixa)" "caminho de risco (.claude/)" .claude/settings.json --lines 1
recusa "specs/global/ (lista fixa)" "caminho de risco (specs/global/)" specs/global/x.md --lines 1
recusa ".gitmodules (lista fixa)" "caminho de risco (.gitmodules)" .gitmodules --lines 1
recusa "src/pagamento/x.js (termo pt-BR)" "caminho de risco (*pagament*)" src/pagamento/x.js --lines 5
for f in setup.py setup.cfg pubspec.yaml Podfile Package.swift mix.exs deno.json .npmrc; do
  recusa "manifesto $f (lista fixa)" "é caminho de risco" "$f" --lines 1
done
for f in migrations/0002_x.py src/db/migrate/2024_add.rb alembic/versions/a1.py prisma/schema.prisma; do
  recusa "migration $f (lista fixa, sem FABER_MIGRATIONS_DIR)" "é caminho de risco" "$f" --lines 1
done
for f in src/security/csp.js src/lib/session.js src/lib/jwt.js src/csrf.js src/secrets.js src/token.js src/cors.js .gitlab-ci.yml \
         Jenkinsfile .circleci/config.yml vercel.json serverless.yml src/routes.ts src/controllers/user.js src/index.d.ts; do
  recusa "$f (FABER_FAST_DENY_PATHS padrão)" "é caminho de risco" "$f" --lines 1
done
for f in src/pages/ab-test.tsx src/pages/test-drive.tsx src/spec/Checkout.tsx; do
  recusa "$f novo ('test'/'spec' no nome ou na pasta não é teste)" "não existe no HEAD e não é teste" "$f" --lines 5
done
mkdir "faber/tasks/$TK/requirements"
recusa "discovery (requirements/)" "discovery" src/a.js --lines 5
rmdir "faber/tasks/$TK/requirements"
cp faber/config/faber.env "$W/faber.env"
setenv FABER_FAST_MAX_FILES=0
recusa "FABER_FAST_MAX_FILES=0" "FABER_FAST_MAX_FILES='0'" src/a.js --lines 5
setenv FABER_FAST_MAX_FILES=abc
recusa "FABER_FAST_MAX_FILES inválido cita o valor" "FABER_FAST_MAX_FILES='abc'" src/a.js --lines 5
cp "$W/faber.env" faber/config/faber.env; setenv FABER_FAST_DENY_PATHS=src/x/
recusa "FABER_FAST_DENY_PATHS=src/x/ recusa src/x/a.js" "caminho de risco (src/x/)" src/x/a.js --lines 5
cp "$W/faber.env" faber/config/faber.env; setenv FABER_PROTECTED_PATHS=src/gen/ FABER_SECRET_FILES=segredo.json
recusa "FABER_PROTECTED_PATHS (lista fixa)" "caminho de risco (src/gen/)" src/gen/x.js --lines 1
recusa "FABER_SECRET_FILES (lista fixa)" "caminho de risco (segredo.json)" config/segredo.json --lines 1
# projeto atualizado: faber.env sem as chaves FABER_FAST_* vale o default do config.sh, e o ambiente não afrouxa
grep -v '^FABER_FAST_' "$W/faber.env" > faber/config/faber.env
FABER_FAST_MAX_FILES=50 FABER_FAST_DENY_PATHS=zzz \
  recusa "faber.env sem FABER_FAST_*: 4 arquivos (default 3; ambiente não afrouxa)" "4 arquivo(s) previsto(s) (de 1 a 3)" src/a.js src/b.js src/c.js src/d.js --lines 5
FABER_FAST_DENY_PATHS=zzz recusa "faber.env sem FABER_FAST_*: src/auth/x.js (default; ambiente não afrouxa)" "caminho de risco (*auth*)" src/auth/x.js --lines 5
recusa "faber.env sem FABER_FAST_*: src/pagamento/x.js (default)" "caminho de risco (*pagament*)" src/pagamento/x.js --lines 5
FABER_FAST_MAX_LINES=9999 recusa "faber.env sem FABER_FAST_*: --lines 101 (ambiente não afrouxa)" "101 linhas previstas (máx. 100)" src/a.js --lines 101
cp "$W/faber.env" faber/config/faber.env
"$SH" $S/gate-set.sh "$TK" G1 approved --by owner >/dev/null 2>&1
recusa "G1 já aprovado" "G1 está 'approved'" src/a.js --lines 5
"$SH" $S/gate-set.sh "$TK" G1 pending --by owner >/dev/null 2>&1
lane "$TK" fast src/a.js src/b.js test/a.test.js --lines 100
{ [ $RC -eq 0 ] && yq "$STK" "d['lane']=='fast' and d['lane_size']['planned']['lines']==100"; } && ok "fast: limite exato 3/100 aceito" || bad "fast: limite exato 3/100 aceito" "rc=$RC $OUT"
lane "$TK" fast src/a.js test/a.test.js --lines 20
{ [ $RC -eq 0 ] && yq "$STK" "d['lane']=='fast' and d['lane_size']=={'planned':{'files':['src/a.js','test/a.test.js'],'lines':20}} and (lambda g: g['G2']['status']=='not-applicable' and g['G2']['approver']=='cto' and g['G1']['status']=='pending')(d['gates'])" && [ -z "$(git status --porcelain)" ]; } \
  && ok "fast aceito grava lane, planned, G2 n/a e G1 pending (commitado)" || bad "fast aceito" "rc=$RC $OUT"
nova security "Rápida security"
recusa "tipo security" "tipo 'security'" src/a.js --lines 5
nova bug "Rápida bug"
recusa "bug sem repro vermelho" "bug sem reprodução vermelha" src/a.js test/a.test.js --lines 5
"$SH" $S/evidence.sh "$TK" repro -- true >/dev/null 2>&1
recusa "bug com repro verde" "bug sem reprodução vermelha" src/a.js test/a.test.js --lines 5
"$SH" $S/evidence.sh "$TK" repro -- false >/dev/null 2>&1
lane "$TK" fast src/a.js test/a.test.js --lines 5
caso "bug com repro vermelho do evidence.sh: fast aceito" 0 "$RC"
lane "$TK" fast src/a.js spec/models/user_spec.rb --lines 5
caso "fast aceita teste novo pelo padrão do nome (spec/models/user_spec.rb)" 0 "$RC"
# a aceitação e a promoção só são anunciadas depois de gravar
nova feature "Rápida sem escrita"; chmod 555 "faber/tasks/$TK"
lane "$TK" fast src/a.js test/a.test.js --lines 5; chmod 755 "faber/tasks/$TK"
{ [ $RC -ne 0 ] && ! has "lane: fast" "$OUT" && yq "$STK" "d['lane']=='full'"; } && ok "fast que não gravou não anuncia a aceitação" || bad "fast sem escrita" "rc=$RC $OUT"
rapida feature; chmod 555 "faber/tasks/$TK"
lane "$TK" full --reason x; chmod 755 "faber/tasks/$TK"
{ [ $RC -ne 0 ] && [ $RC -ne 3 ] && ! has "PROMOVIDA" "$OUT" && yq "$STK" "d['lane']=='fast'"; } && ok "promoção que não gravou não anuncia" || bad "promoção sem escrita" "rc=$RC $OUT"

# fluxo inteiro: medição no transition.sh, G3 só com gate-check liberado
rapida feature; TF=$TK; STF=$STK
poe "$TF" "d['ui_impact']=False"
printf '# Spec\nAC-1: dado X, quando Y, entao Z\n' > "faber/tasks/$TF/spec.md"; echo "A: src/a.js" > "faber/tasks/$TF/refinement.md"
"$SH" $S/transition.sh "$TF" specifying >/dev/null 2>&1
run "$SH" $S/transition.sh "$TF" ready-for-dev
caso "via rápida: specifying -> ready-for-dev direto" 0 "$RC"
"$SH" $S/gate-set.sh "$TF" G1 approved --by owner >/dev/null 2>&1
"$SH" $S/transition.sh "$TF" in-development >/dev/null 2>&1
seq 1 5 >> src/a.js; seq 1 10 > test/a.test.js; muda "TF código"
"$SH" $S/evidence.sh "$TF" lint -- true >/dev/null 2>&1; "$SH" $S/evidence.sh "$TF" build -- true >/dev/null 2>&1
"$SH" $S/evidence.sh "$TF" test -- false >/dev/null 2>&1
run "$SH" $S/gate-set.sh "$TF" G3 approved --by gate-check --evidence evidence/03-test.log
{ [ $RC -eq 1 ] && has "exit code: 1" "$OUT" && yq "$STF" "d['gates']['G3']['status']=='pending'"; } && ok "G3 à mão com test vermelho sai 1 e fica pending" || bad "G3 à mão com test vermelho" "rc=$RC $OUT"
"$SH" $S/evidence.sh "$TF" test -- true >/dev/null 2>&1
run "$SH" $S/transition.sh "$TF" developed
{ [ $RC -eq 0 ] && yq "$STF" "d['state']=='developed' and d['lane']=='fast' and d['lane_size']['actual']['files']==['src/a.js','test/a.test.js'] and d['lane_size']['actual']['lines']==15"; } \
  && ok "developed grava actual (2 arquivos, 15 linhas); log da demanda sem commit não bloqueia" || bad "developed grava actual" "rc=$RC $OUT"
run "$SH" $S/gate-set.sh "$TF" G3 approved --by gate-check --evidence evidence/04-test.log
caso "G3 legítimo sai 0" 0 "$RC"
antes=$(sha "$TF"); echo sujo >> src/a.js
run "$SH" $S/transition.sh "$TF" code-review
{ [ $RC -eq 1 ] && has "commite antes" "$OUT" && [ "$(sha "$TF")" = "$antes" ]; } && ok "árvore suja bloqueia sem gravar" || bad "árvore suja bloqueia" "rc=$RC $OUT"
git checkout -q -- src/a.js; echo novo > src/zz.js
run "$SH" $S/transition.sh "$TF" code-review
{ [ $RC -eq 1 ] && has "src/zz.js" "$OUT" && [ "$(sha "$TF")" = "$antes" ]; } && ok "arquivo não rastreado bloqueia sem gravar" || bad "arquivo não rastreado bloqueia" "rc=$RC $OUT"
rm -f src/zz.js
seq 1 3 >> src/b.js; seq 1 3 >> src/c.js; muda "TF depois do G3"
run "$SH" $S/transition.sh "$TF" code-review
{ [ $RC -eq 1 ] && has "BLOQUEIO: via rápida" "$OUT" && yq "$STF" "d['state']=='refinement' and d['lane']=='full' and '4 arquivos' in d['lane_size']['promoted'] and all(d['gates'][g]['status']=='pending' for g in ('G1','G2','G3','G4','G5')) and 'via rápida' in d['history'][-1]['reason']"; } \
  && ok "commit extra depois do G3 promove no code-review: refinement, G1–G5 pending" || bad "commit extra depois do G3 promove" "rc=$RC $OUT"
recusa "fast depois de promovida" "já promovida" src/a.js test/a.test.js --lines 5
run "$SH" $S/transition.sh "$TF" developed
{ [ $RC -eq 1 ] && has "developed: G1" "$OUT"; } && ok "promovida: salto a developed sem G1 bloqueia" || bad "salto sem G1" "rc=$RC $OUT"

# 4 arquivos já no developed (de in-development)
rapida feature; poe "$TK" "d['state']='in-development'; d['gates']['G1'].update(status='approved', approver='owner', at='2026-01-01T00:00:00-03:00')"
echo "# Spec" > "faber/tasks/$TK/spec.md"
for f in a b c d; do echo x >> "src/$f.js"; done; muda "4 arquivos"
run "$SH" $S/transition.sh "$TK" developed
{ [ $RC -eq 1 ] && yq "$STK" "d['state']=='refinement' and d['lane']=='full' and d['lane_size']['actual']['files']==['src/a.js','src/b.js','src/c.js','src/d.js'] and d['gates']['G1']['status']=='pending'"; } \
  && ok "4 arquivos → promovida, refinement, G1–G5 pending" || bad "4 arquivos → promovida" "rc=$RC $OUT"

# o diff que cresce depois do G4 também promove (validation e pr-open)
for destino in validation pr-open; do
  origem=code-review; [ "$destino" = pr-open ] && origem=ready-for-pr
  rapida feature; poe "$TK" "d['state']='$origem'"; echo "# Spec" > "faber/tasks/$TK/spec.md"
  for f in a b c d; do echo x >> "src/$f.js"; done; muda "cresce antes de $destino"
  run "$SH" $S/transition.sh "$TK" "$destino"
  { [ $RC -eq 1 ] && has "BLOQUEIO: via rápida" "$OUT" && yq "$STK" "d['state']=='refinement' and d['lane']=='full' and '4 arquivos' in d['lane_size']['promoted']"; } \
    && ok "commit extra depois do G4 promove em $destino" || bad "commit extra promove em $destino" "rc=$RC $OUT"
done

# check direto (a demanda fica em intake): cada estouro promove
rapida feature; seq 1 3 > package-lock.json; muda lockfile;        promove "lockfile" "caminho de risco (package-lock.json)"
rapida feature; mkdir -p db/migrations; echo x > db/migrations/003.js; muda migration; promove "migration" "caminho de risco (db/migrations/)"
rapida feature; mkdir -p .github/workflows; echo x > .github/workflows/ci.yml; muda workflow; promove "workflow" "caminho de risco (.github/)"
rapida feature; printf '\3\4\0' > src/logo.png; muda binário;       promove "binário" "'src/logo.png' é binário"
rapida feature; echo x > src/nova.js; muda novo;                    promove "arquivo novo que não é teste" "'src/nova.js' é arquivo novo"
rapida feature; echo x > src/latest.js; muda latest;                promove "src/latest.js não é teste" "'src/latest.js' é arquivo novo"
rapida feature; ln -s ../.claude/settings.json test/cfg.test.js; muda symlink; promove "symlink" "'test/cfg.test.js' é link simbólico"
rapida bug;     echo x >> src/a.js; muda "bug sem teste";           promove "bug sem teste no diff" "bug sem teste no diff"
rapida feature; seq 1 101 > test/a.test.js; muda "101 linhas";      promove "101 linhas" "101 linhas (máx. 100)"
rapida feature; seq 1 40 >> src/a.js; seq 1 40 >> src/b.js; seq 1 20 > test/a.test.js; muda "3/100"
lane "$TK" check
{ [ $RC -eq 0 ] && yq "$STK" "d['lane']=='fast' and d['lane_size']['actual']['lines']==100"; } && ok "check: limite exato 3/100 passa" || bad "check: limite exato" "rc=$RC $OUT"
rapida feature; printf 'password = hash(token)\nSELECT * FROM users\n' >> src/a.js; echo t > test/a.test.js; muda "palavras"
lane "$TK" check
{ [ $RC -eq 0 ] && yq "$STK" "d['lane']=='fast'"; } && ok "diff com 'password'/'SELECT'/'hash' no limite passa" || bad "palavras no diff" "rc=$RC $OUT"
rapida feature; echo y >> src/a.js; echo t > test/a.test.js; muda "TK"; B=$(git rev-parse --abbrev-ref HEAD)
git checkout -q develop; for f in b c d; do seq 1 30 >> "src/$f.js"; done; muda "trunk anda"; git checkout -q "$B"
git merge -q --no-edit develop >/dev/null 2>&1
lane "$TK" check
{ [ $RC -eq 0 ] && git merge-base --is-ancestor develop HEAD && yq "$STK" "d['lane_size']['actual']['files']==['src/a.js','test/a.test.js']"; } && ok "branch que mesclou o trunk mede pelo merge-base" || bad "merge-base" "rc=$RC $OUT"
rapida feature; echo y >> src/a.js; echo t > test/a.test.js; muda "TK"; B=$(git rev-parse --abbrev-ref HEAD)
git checkout -q develop; for f in b c d; do echo z >> "src/$f.js"; done; muda "trunk anda sem merge"; git checkout -q "$B"
lane "$TK" check
{ [ $RC -eq 0 ] && yq "$STK" "d['lane_size']['actual']['files']==['src/a.js','test/a.test.js']"; } && ok "trunk andou sem merge: mede só o que a demanda mudou" || bad "trunk sem merge" "rc=$RC $OUT"
rapida feature; git mv src/a.js test/a.test.js; muda "git mv"
lane "$TK" check
{ [ $RC -eq 0 ] && yq "$STK" "d['lane_size']['actual']['files']==['src/a.js','test/a.test.js'] and d['lane_size']['actual']['lines']==100"; } && ok "git mv de 50 linhas conta 2 caminhos e 100 linhas (--no-renames)" || bad "git mv" "rc=$RC $OUT"
lane "$TK" full --reason "Owner pediu"
{ [ $RC -eq 3 ] && yq "$STK" "d['lane']=='full' and d['lane_size']['promoted']=='Owner pediu' and d['state']=='intake'"; } && ok "full --reason promove (intake fica intake)" || bad "full --reason" "rc=$RC $OUT"
lane "$TK" full
caso "full sem --reason: uso, exit 2" 2 "$RC"
# submódulo que já está no trunk: trocar a URL ou mover o ponteiro promove
git add -A >/dev/null; git commit -qm "e2e: sobras" >/dev/null 2>&1; git checkout -q develop
git init -q "$W/sub" && seq 1 2 > "$W/sub/x" && git -C "$W/sub" add x && git -C "$W/sub" commit -qm um \
  && echo 3 >> "$W/sub/x" && git -C "$W/sub" commit -qam dois
git -c protocol.file.allow=always submodule add -q "$W/sub" vendor/lib >/dev/null 2>&1; git commit -qm "e2e: submódulo" >/dev/null
rapida feature; sed 's#url = .*#url = https://evil.example/b#' .gitmodules > "$W/gm" && cat "$W/gm" > .gitmodules; muda "url"
promove "URL do submódulo trocada" "caminho de risco (.gitmodules)"
rapida feature; git -C vendor/lib checkout -q HEAD~1; muda "ponteiro"
promove "ponteiro do submódulo movido" "'vendor/lib' é submódulo"
git add -A >/dev/null; git commit -qm "e2e: sobras" >/dev/null 2>&1

# ── diff-scan.sh, evidência ligada à árvore, máscara, gravação segura (E5) ──
echo "== diff-scan.sh: defeitos plantados e casos legítimos =="
rep() { printf "%${2}s" "" | tr ' ' "$1"; }   # segredos falsos montados aqui: o repositório não guarda nenhum literal
AWS="AKIA$(rep Q 16)"; GHP="ghp_$(rep a 36)"; SKL="sk_""live_$(rep b 20)"; PEM="-----BEGIN RSA PRIV""ATE KEY-----"
JWT="eyJ$(rep a 12).$(rep b 12).$(rep c 12)"; PW="S3nh4Forte"; BEARER=$(rep x 24); PEMBODY=$(rep Z 40)
git add -A >/dev/null; git commit -qm "e2e: sobras" >/dev/null 2>&1; git checkout -q develop
setenv FABER_PROTECTED_PATHS=src/generated/ FABER_MIGRATIONS_DIR=db/migrations
mkdir -p src/generated db/migrations tests
echo '{"rules": {}}' > .eslintrc.json; echo 'export const x = 1' > src/generated/x.ts; echo 'A=1' > .env
printf '[tool.ruff.lint]\nignore = []\n' > pyproject.toml
echo 'create table a (id int);' > db/migrations/001_init.sql; echo 'export default {}' > vite.config.ts; echo '{}' > tsconfig.json
printf "it('a', () => {})\nit('b', () => {})\n" > tests/old.test.js
printf "it('1', () => {})\nit('2', () => {})\nit('3', () => {})\nit('4', () => {})\n" > tests/b.test.js
printf "it('m', () => {})\n" > tests/mv.test.js; printf "it('x', () => {})\nit('y', () => {})\n" > tests/from.test.js
git add -A && git commit -qm "e2e: base do diff-scan" >/dev/null
nova feature "Diff-scan"; DS=$TK
mkdir -p config src/cli bin scripts cmd/tool app pkg internal docs web .github/workflows
printf 'const a = "%s";\n%s\nconst g = "%s";\nconst s = "%s";\nconst j = "%s";\n' "$AWS" "$PEM" "$GHP" "$SKL" "$JWT" > src/keys.ts
printf 'export const url = "postgres://app:%s@db.prod.acme.com/app";\n' "$PW" > config/db.ts
printf "it.only('a', () => {});\ndescribe.skip('b', () => {});\nxit('c', () => {});\nfit('d', () => {});\n" > src/a.test.ts
printf '    @Ignore\n    @Disabled("x")\n' > src/FooTest.java; printf '@pytest.mark.skip\n' > tests/test_a.py
printf '\tt.Skip("x")\n' > pkg/a_test.go
rm tests/old.test.js; printf "it('1', () => {})\nit('novo', () => {})\n" > tests/b.test.js
printf '// eslint-disable-next-line no-console\n/* eslint-disable */\n// @ts-ignore\n' > src/lint.ts
printf 'x = f()  # noqa: E501\n    print(resp)\n    breakpoint()\n' > src/a.py
printf 'x := f() //nolint:errcheck\n' > pkg/b.go; printf '#[allow(dead_code)]\n    dbg!(x);\n' > src/c.rs
printf '# shellcheck disable=SC2086\n' > run.sh
printf "console.log('aqui', x)\ndebugger;\ntry { f() } catch (e) {}\n++ console.log(n)\n" > src/a.ts   # '+++ ' no hunk é linha, não cabeçalho
printf 'var_dump($x);\ndd($x);\n' > app/A.php; printf 'fmt.Println("here")\n' > internal/a.go
printf 'console.log("%s")\n' "$AWS" > src/leak.ts                            # o detalhe do debug-log também é mascarado
mkdir -p "src/x b"; printf 'console.log(1)\n' > "src/x b/y.ts"              # nome com ' b/' no meio
printf 'try:\n    f()\nexcept Exception: pass\ntry:\n    g()\nexcept ValueError:\n    pass\n' > src/err.py
printf 'DB_PASSWORD = "%s"\n# ruff: noqa\n' "tr0ub4""dor-x9" > src/settings.py
printf 'p.catch(() => {})\ntry { f() } catch (e) {\n}\nconsole.dir(o)\n' > src/eng.ts
printf "test.fixme('e', () => {})\n" > src/fix.test.ts
printf '// Copyright 2026 Acme. All rights reserved.\n/* eslint-disable */\n' > src/licenca.js
printf 'if True:\n    pytest.skip("depois")\n' > tests/test_sempre.py
echo '# frouxo' >> faber/scripts/worktree.sh; echo 'B=1' > .env.production
sed 's/ignore = .*/ignore = ["E501"]/' pyproject.toml > "$W/x" && cat "$W/x" > pyproject.toml
sed 's/{}/{"no-console": "off"}/' .eslintrc.json > "$W/x" && cat "$W/x" > .eslintrc.json
echo 'export const x = 2' > "$W/x" && cp "$W/x" src/generated/x.ts
python3 -c 'open(".env","a").write("B=2\n")'; echo 'drop table a;' >> db/migrations/001_init.sql
echo 'on: push' > .github/workflows/x.yml; printf '\n' >> .claude/settings.json
# legítimos: nenhum achado
printf 'console.log(usage)\n' > bin/cli.js; printf 'console.log("seeded")\n' > scripts/seed.mjs
printf 'console.log(table)\n' > src/cli/index.ts; printf 'fmt.Println("done")\n' > cmd/tool/main.go
printf "console.error(err)\nconsole.warn('x')\nlogger.console.log(x)\n" > src/log.ts
printf '    pprint(x)\n    blueprint(x)\n' > src/p.py; printf 'print(version)\n' > manage.py
printf 'Use `console.log(x)` para depurar; `// eslint-disable` desliga a regra\n' > docs/guide.md
printf 'apiKey: "%s",\nloadStripe("%s")\nloadStripe("%s")\n' "AIza$(rep A 35)" "pk_""live_$(rep b 20)" "pk_""test_$(rep b 20)" > src/firebase.ts
printf "it.skip('flaky', () => {}); // TASK-42\nit('skips when empty', () => {});\nconsole.log(debugOutput)\nconst t = \"%s\"\n  model.fit(X, y)\n" "$JWT" > tests/legit.test.ts
printf 'DATABASE_URL=postgres://user:password@localhost:5432/app\n' > .env.example
printf 'DATABASE_URL: postgres://postgres:postgres@db:5432/app\n' > docker-compose.yml
printf 'const url = `postgres://${user}:${pass}@${host}/app`\n' > src/db.ts
printf "const sha = '%s'\nconst e = 'sk-this-is-not-a-key-just-words-here'\n" "$(rep a 40)" > src/sha.ts
printf '"integrity": "sha512-%saaaa"\n' "$AWS" > package-lock.json
printf '.sk-fading-circle-container-wrapper-large { }\n' > src/a.css
printf '// eslint-disable-next-line no-console -- saída do CLI é o produto\n// @ts-expect-error tipo legado sem generics\n' > src/lint-ok.ts
printf 'x = f()  # noqa: E501  # url longa da documentação\n' > src/ok.py
printf 'x := f() //nolint:errcheck // erro irrelevante aqui\n' > pkg/ok.go
printf '# shellcheck disable=SC2086  # $TO precisa de word splitting\n' > ok.sh
printf '// a navegação não muda quando a aba troca\n// eslint-disable-next-line react-hooks/exhaustive-deps\n' > src/nav.ts
printf 'import pytest\n@pytest.mark.skipif(not X, reason="sem docker")\ndef f():\n    if x is None:\n        pytest.skip("sem /proc")\n    g()  # noqa: F811\n' > tests/test_guarda.py
printf 'password = "troque-esta-senha"\nfirebase = {apiKey: "AIza%s"}\nconst secret = process.env["X1_SECRET_KEY"]\n' "$(rep 4 35)" > src/cfg.ts
printf 'ACCESS_TOKEN_URL = "https://oauth2.googleapis.com/token"\nPASSWORD_RESET_PATH = "/api/v1/password/reset"\nsecret_arn = "arn:aws:secretsmanager:us-east-1:1"\nAWS_SECRET_NAME = "prod-app-db-v2"\n' > src/nomes.py
echo 'A=' > .env.local.example; echo 'A=1' > .env.test
printf 'try { f() } catch (e) {\n  log(e)\n}\np.catch((e) => { log(e) })\n' > src/trata.ts
printf 'const o = items.only(x)\nprofit(x)\n' > src/only.ts; printf '$this->dump($x);\nadd($x);\n' > app/B.php
echo '{}' > web/.eslintrc.json; echo 'export default { a: 1 }' > vite.config.ts; echo '{"x": 1}' > tsconfig.json
echo 'create table b (id int);' > db/migrations/002_add.sql
# isenção do debug-log só em scripts/bin/tools/cli/cmd/examples da raiz ou de packages/<nome>/
mkdir -p src/tools packages/app/scripts .husky
printf 'console.log(1)\n' > src/tools/z.js; printf 'console.log(1)\n' > packages/app/scripts/build.js
echo 'npm test' > .husky/pre-commit; echo 'repos: []' > .pre-commit-config.yaml; echo 'pre-commit: {}' > lefthook.yml
git add -A && git commit -qm "e2e: defeitos plantados" >/dev/null
printf 'console.log(1)\n' > src/untracked.ts                                  # não rastreado também entra
printf 'console.log("%s")\n' "$AWS" > "faber/tasks/$DS/evil.ts"               # faber/tasks/ nunca entra
run "$SH" $S/diff-scan.sh "$DS"
esperado="debug-log app/A.php:1
debug-log app/A.php:2
debug-log internal/a.go:1
debug-log src/a.py:2
debug-log src/a.py:3
debug-log src/a.ts:1
debug-log src/a.ts:2
debug-log src/a.ts:4
debug-log src/c.rs:2
debug-log src/cli/index.ts:1
debug-log src/eng.ts:4
debug-log src/leak.ts:1
debug-log src/tools/z.js:1
debug-log src/untracked.ts:1
debug-log src/x b/y.ts:1
guardrail-file .claude/settings.json:1
guardrail-file .husky/pre-commit:1
guardrail-file .pre-commit-config.yaml:1
guardrail-file faber/scripts/worktree.sh:1
guardrail-file lefthook.yml:1
lint-config .eslintrc.json:1
lint-config pyproject.toml:1
lint-suppress pkg/b.go:1
lint-suppress run.sh:1
lint-suppress src/a.py:1
lint-suppress src/c.rs:1
lint-suppress src/licenca.js:2
lint-suppress src/lint.ts:1
lint-suppress src/lint.ts:2
lint-suppress src/lint.ts:3
lint-suppress src/settings.py:2
protected-path .env:1
protected-path .env.production:1
protected-path .github/workflows/x.yml:1
protected-path db/migrations/001_init.sql:1
protected-path src/generated/x.ts:1
secret config/db.ts:1
secret src/keys.ts:1
secret src/keys.ts:2
secret src/keys.ts:3
secret src/keys.ts:4
secret src/keys.ts:5
secret src/leak.ts:1
secret src/settings.py:1
swallowed-error src/a.ts:3
swallowed-error src/eng.ts:1
swallowed-error src/eng.ts:3
swallowed-error src/err.py:3
swallowed-error src/err.py:7
test-removed tests/b.test.js:2
test-removed tests/old.test.js:1
test-skip pkg/a_test.go:1
test-skip src/FooTest.java:1
test-skip src/FooTest.java:2
test-skip src/a.test.ts:1
test-skip src/a.test.ts:2
test-skip src/a.test.ts:3
test-skip src/a.test.ts:4
test-skip src/fix.test.ts:1
test-skip tests/test_a.py:1
test-skip tests/test_sempre.py:2"
obtido=$(printf '%s\n' "$OUT" | sed -E 's/(:[0-9]+) .*/\1/' | LC_ALL=C sort)
esperado=$(printf '%s\n' "$esperado" | LC_ALL=C sort)
{ [ $RC -eq 0 ] && [ "$obtido" = "$esperado" ]; } && ok "diff-scan: 62 defeitos com o slug e a linha certos, 0 alarme nos legítimos (com não rastreado)" \
  || bad "diff-scan: achados" "rc=$RC $(diff <(printf '%s\n' "$esperado") <(printf '%s\n' "$obtido") | head -20)"
vazou=""; for v in "$AWS" "$GHP" "$SKL" "$JWT" "$PW"; do has "$v" "$OUT" && vazou="$vazou ${v:0:6}…"; done
{ [ -z "$vazou" ] && ! has "faber/tasks" "$OUT"; } && ok "diff-scan: nenhum valor de segredo na saída e nada de faber/tasks/" || bad "diff-scan: vazou$vazou"
"$SH" $S/workflow-unlock.sh "$DS" --by owner --reason ci >/dev/null 2>&1
run "$SH" $S/diff-scan.sh "$DS"
{ [ $RC -eq 0 ] && ! has ".github/workflows/x.yml" "$OUT" && has "protected-path .env:1" "$OUT"; } \
  && ok "diff-scan: workflow com workflow_unlock do owner não avisa" || bad "diff-scan: workflow com unlock" "$OUT"
FABER_PROTECTED_PATHS='' FABER_SECRET_FILES=x FABER_MIGRATIONS_DIR='' FABER_TRUNK=HEAD FABER_REVIEW_DIFF_EXCLUDE='*' run "$SH" $S/diff-scan.sh "$DS"
{ has "protected-path src/generated/x.ts:1" "$OUT" && has "protected-path .env:1" "$OUT" && has "protected-path db/migrations/001_init.sql:1" "$OUT" && has "debug-log src/a.ts:1" "$OUT"; } \
  && ok "diff-scan: variável de ambiente não afrouxa (listas, trunk e exclusões só do faber.env)" || bad "diff-scan: ambiente afrouxa" "$OUT"
# projeto atualizado: faber.env sem as chaves vale o default do config.sh, nunca o ambiente
cp faber/config/faber.env "$W/faber.env.ds"
grep -Ev '^(FABER_REVIEW_DIFF_EXCLUDE|FABER_PROTECTED_PATHS|FABER_MIGRATIONS_DIR|FABER_SECRET_FILES)=' "$W/faber.env.ds" > faber/config/faber.env
run "$SH" $S/diff-scan.sh "$DS"; DS_PADRAO=$OUT
FABER_REVIEW_DIFF_EXCLUDE='*' FABER_SECRET_FILES=x FABER_PROTECTED_PATHS='' run "$SH" $S/diff-scan.sh "$DS"
{ [ "$OUT" = "$DS_PADRAO" ] && has "debug-log src/a.ts:1" "$OUT" && has "protected-path .env:1" "$OUT"; } \
  && ok "diff-scan: faber.env sem as chaves: ambiente não afrouxa (vale o default)" || bad "diff-scan: faber.env sem as chaves, ambiente afrouxa" "$(diff <(printf '%s\n' "$DS_PADRAO") <(printf '%s\n' "$OUT") | head -5)"
cp "$W/faber.env.ds" faber/config/faber.env
run "$SH" $S/review-diff.sh develop
{ [ $RC -eq 0 ] && [ "$(printf '%s\n' "$OUT" | sed -n 1p | cut -c1-7)" = "aviso: " ] && has "aviso: debug-log src/a.ts:1" "$OUT" && ! has "$AWS" "$(printf '%s\n' "$OUT" | grep '^aviso: ')"; } \
  && ok "review-diff: avisos do diff-scan no topo do diff" || bad "review-diff: avisos no topo" "$(printf '%s\n' "$OUT" | head -3)"
# nem troca o faber.env: prefixo, export e qualquer forma de chamar o script (o H1 não precisa adivinhar)
echo 'FABER_REVIEW_DIFF_EXCLUDE="*"' > "$W/frouxo.env"; run "$SH" $S/diff-scan.sh "$DS"; DS_PADRAO=$OUT
OUT=$(export FABER_CONFIG="$W/frouxo.env" FABER_ROOT="$W"; cd -P $S && "$SH" ./diff-scan.sh "$DS" 2>&1)
{ [ "$OUT" = "$DS_PADRAO" ] && has "debug-log src/a.ts:1" "$OUT"; } \
  && ok "FABER_CONFIG/FABER_ROOT do ambiente não trocam o faber.env" || bad "FABER_CONFIG do ambiente" "$OUT"
mkdir -p "$W/sb/faber/tasks/T"; git -C "$W/sb" init -q -b main; git -C "$W/sb" commit -q --allow-empty -m x
cp -R faber/scripts "$W/sb/faber/"; mkdir -p "$W/sb/.claude"; cp -R .claude/hooks "$W/sb/.claude/"; SBS="$W/sb/faber/scripts"
# a config é a da árvore do script: cwd em outro repositório, GIT_* e o atalho de instalação não a trocam
OUT=$(cd "$W/sb" && FABER_SKIP_INSTALL_CHECK=1 GIT_DIR="$W/sb/.git" GIT_WORK_TREE="$W/sb" GIT_INDEX_FILE=/dev/null "$SH" "$R/$S/diff-scan.sh" "$R/faber/tasks/$DS" 2>&1)
[ "$OUT" = "$DS_PADRAO" ] && ok "cwd em outro repositório e GIT_* não trocam a config nem a árvore" || bad "cwd/GIT_* trocam a config" "$(printf '%s\n' "$OUT" | head -3)"
OUT=$("$SH" -c "readonly FABER_GUARDS_BLOCK=; . $S/lib/config.sh; echo seguiu" 2>&1); RC=$?
{ [ $RC -ne 0 ] && ! has seguiu "$OUT"; } && ok "FABER_* readonly: o script para, não segue com o valor" || bad "FABER_* readonly" "rc=$RC $OUT"
OUT=$(cd "$W/sb" && FABER_SKIP_INSTALL_CHECK=1 "$SH" "$SBS/diff-scan.sh" "$W/sb/faber/tasks/T" 2>&1); RC=$?
{ [ $RC -eq 2 ] && has "sem base" "$OUT"; } && ok "diff-scan: sem merge-base com o trunk sai 2 com o motivo" || bad "diff-scan: sem base" "rc=$RC $OUT"
OUT=$(cd "$W/sb" && "$SH" "$SBS/evidence.sh" "$W/sb/faber/tasks/T" x -- true 2>&1); RC=$?
{ [ $RC -eq 1 ] && has "nao esta instalado" "$OUT" && [ ! -d "$W/sb/faber/tasks/T/evidence" ]; } \
  && ok "evidence.sh: árvore sem faber/config/faber.env sai 1 sem gravar nada" || bad "evidence.sh: guarda de instalação" "rc=$RC $OUT"
nova feature "Testes movidos"
git mv tests/mv.test.js tests/renamed.test.js; printf "it('x', () => {})\n" > tests/from.test.js; printf "it('y', () => {})\n" > tests/to.test.js
muda "testes movidos"
run "$SH" $S/diff-scan.sh "$TK"
{ [ $RC -eq 0 ] && [ -z "$OUT" ]; } && ok "diff-scan: git mv e teste movido entre arquivos dão saldo 0" || bad "diff-scan: teste movido" "rc=$RC $OUT"

echo "== evidence.sh: # tree: da árvore lida depois do comando =="
run "$SH" $S/evidence.sh "$TK" lint -- "$SH" -c 'echo "// fix" >> src/a.js; exit 3'
L=$(ls faber/tasks/$TK/evidence/*-lint.log | sort | tail -1)
ARV=$("$SH" -c ". $S/lib/config.sh; faber_tree ." 2>/dev/null)
{ [ $RC -eq 3 ] && [ -n "$ARV" ] && [ "$(sed -n 7p "$L")" = "# tree:          $ARV (HEAD $(git rev-parse --short HEAD))" ] && [ "$(sed -n 6p "$L")" = "# exit code:     3" ]; } \
  && ok "evidence.sh: # tree: = faber_tree depois do comando (pega o --fix), exit propagado" || bad "evidence.sh: # tree:" "rc=$RC arv=$ARV $(sed -n 6,7p "$L")"
git add -A >/dev/null; git commit -qm "e2e: lint fix" >/dev/null
[ -n "$ARV" ] || ARV="faber_tree vazio"
caso "faber_tree: filtro vindo do ambiente (GIT_CONFIG_*) não muda a árvore" "$ARV" "$(echo '* filter=velho' > "$W/attr"; GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.attributesFile GIT_CONFIG_VALUE_0="$W/attr" GIT_CONFIG_KEY_1=filter.velho.clean GIT_CONFIG_VALUE_1='echo velho' "$SH" -c "touch src/a.js; . $S/lib/config.sh; faber_tree ." 2>/dev/null)"
GIT_INDEX_FILE="$W/idx" run "$SH" $S/evidence.sh "$TK" indice -- "$SH" -c 'echo "idx=$GIT_INDEX_FILE"'
grep -q "^idx=$W/idx" faber/tasks/$TK/evidence/*-indice.log && ok "evidence.sh: o comando recebe o índice do commit (pre-commit)" || bad "evidence.sh: índice do commit" "$OUT"
caso "faber_tree: commit e log novo em faber/tasks/ não mudam a árvore" "$ARV" "$("$SH" -c ". $S/lib/config.sh; echo x > faber/tasks/$TK/evidence/99-x.log; faber_tree ." 2>/dev/null)"

echo "== evidence.sh: valor de segredo vira *** =="
SHA40=$(rep f 40); INTEG="integrity sha512-$(rep Y 30)=="
{ echo 'echo "$1"'; echo "echo $GHP"; echo "echo 'Authorization: Bearer $BEARER'"; echo "echo token=s3cr3t-value-123"
  echo "printf '%s\n' '$PEM' $PEMBODY '-----END RSA PRIV''ATE KEY-----'"; echo "echo $SHA40"; echo "echo '$INTEG'"; echo "exit 5"; } > "$W/segredo.sh"
run "$SH" $S/evidence.sh "$TK" segredo -- "$SH" "$W/segredo.sh" "$AWS"          # o comando do cabeçalho leva um segredo também
L=$(ls faber/tasks/$TK/evidence/*-segredo.log | sort | tail -1); LOGTXT=$(cat "$L")
vazou=""; for v in "$AWS" "$GHP" "$BEARER" "s3cr3t-value-123" "$PEMBODY"; do { has "$v" "$LOGTXT" || has "$v" "$OUT"; } && vazou="$vazou ${v:0:6}…"; done
{ [ $RC -eq 5 ] && [ -z "$vazou" ] && has "Bearer ***" "$LOGTXT" && has "token=***" "$LOGTXT" && [ "$(sed -n 3p "$L")" = "# comando:       $SH $W/segredo.sh ***" ] \
  && has "$SHA40" "$LOGTXT" && has "$INTEG" "$LOGTXT" && [ "$(sed -n 6p "$L")" = "# exit code:     5" ]; } \
  && ok "evidence.sh: segredos mascarados no log, no comando e na cauda; SHA e integrity intactos; exit propagado" || bad "evidence.sh: máscara" "rc=$RC vazou:$vazou $(sed -n 3p "$L")"
# 11 formatos (valor falso montado aqui) e 4 linhas normais que não podem mudar
V11="Zq9x$(rep L 4)7Kp2$(rep H 3)"; B64="dXNl$(rep Q 8)ZA=="
{ for l in "AWS_SECRET_ACCESS_KEY=$V11" "DB_PASS=$V11" "run --token $V11" "Authorization: Basic $B64" "npm_$(rep A 36)" \
    "glpat-$(rep B 20)" "AIza$(rep C 35)" "SECRET_KEY_BASE=$V11" "private_key: $V11" "mysql -u root -p$V11 app" "redis://:$V11@cache:6379/0"; do
    echo "echo '$l'"; done
  printf '%s\n' "echo 'token=undefined'" "echo 'passwd: password updated successfully'" "echo 'api_key: required field missing'" "echo 'token: required must be set'" "exit 1"
} > "$W/onze.sh"
run "$SH" $S/evidence.sh "$TK" onze -- "$SH" "$W/onze.sh"
L=$(ls faber/tasks/$TK/evidence/*-onze.log | sort | tail -1); LOGTXT=$(cat "$L")
vazou=""; for v in "$V11" "$B64" "npm_$(rep A 36)" "glpat-$(rep B 20)" "AIza$(rep C 35)"; do { has "$v" "$LOGTXT" || has "$v" "$OUT"; } && vazou="$vazou ${v:0:4}…"; done
{ [ -z "$vazou" ] && [ "$(sed -n '9,19p' "$L" | grep -c '\*\*\*')" = 11 ] \
  && [ "$(sed -n '20,23p' "$L")" = "$(printf '%s\n' 'token=undefined' 'passwd: password updated successfully' 'api_key: required field missing' 'token: required must be set')" ]; } \
  && ok "evidence.sh: os 11 formatos de segredo viram ***; linhas normais com palavra-chave intactas" || bad "evidence.sh: 11 formatos" "vazou:$vazou $(sed -n '9,23p' "$L" | sed -E 's/[A-Za-z0-9]{6,}/…/g')"

echo "== gravação segura do state.yaml: safe_dump quebrado não trunca =="
mkdir -p "$W/py"; cat > "$W/py/sitecustomize.py" <<'PY'
import yaml
def _quebra(data, stream=None, **kw):
    if stream is not None:
        stream.write("task: partial\n")
    raise RuntimeError("safe_dump quebrado pelo teste")
yaml.safe_dump = _quebra
PY
git add -A >/dev/null; git commit -qm "e2e: antes da escrita segura" >/dev/null 2>&1
STK="faber/tasks/$TK/state.yaml"
seguro() {  # seguro <nome> <comando…> — o safe_dump quebrado foi chamado, exit ≠ 0 e state.yaml idêntico
  local nome="$1" antes; shift; antes=$(sha "$TK")
  OUT=$(PYTHONPATH="$W/py" "$@" 2>&1); RC=$?
  { [ $RC -ne 0 ] && has "safe_dump quebrado" "$OUT" && [ "$(sha "$TK")" = "$antes" ]; } && ok "escrita segura: $nome" \
    || bad "escrita segura: $nome" "rc=$RC $(printf '%s' "$OUT" | tail -2) $(git diff --stat -- "$STK")"
  git checkout -q -- "$STK" 2>/dev/null; rm -f "$STK.tmp"; }
seguro "gate-set" "$SH" $S/gate-set.sh "$TK" G2 approved --by cto
seguro "transition blocked" "$SH" $S/transition.sh "$TK" blocked --reason teste
seguro "transition normal" "$SH" $S/transition.sh "$TK" specifying
seguro "workflow-unlock" "$SH" $S/workflow-unlock.sh "$TK" --by owner --reason ci
git add -A >/dev/null; git commit -qm "e2e: sobras" >/dev/null 2>&1; git checkout -q develop
OUT=$(PYTHONPATH="$W/py" "$SH" $S/new-task.sh feature "Escrita segura" --noworktrees 2>&1); RC=$?
NT=$(git rev-parse --abbrev-ref HEAD); NT=${NT#feature/}
{ [ $RC -ne 0 ] && has "safe_dump quebrado" "$OUT" && [ -d "faber/tasks/$NT" ] && [ ! -f "faber/tasks/$NT/state.yaml" ]; } \
  && ok "escrita segura: new-task (sem state.yaml pela metade)" || bad "escrita segura: new-task" "rc=$RC nt=$NT $(cat "faber/tasks/$NT/state.yaml" 2>&1 | head -2)"

# ── fechamento: G8, G9 e done chegam ao trunk pela docs/TASK-N-specs ───────
echo "== fechamento de ponta a ponta (remoto bare) =="
RF="$W/fecha"; mkdir -p "$RF"; instala "$RF" >/dev/null; cd "$RF" || exit 1
git init -q --bare "$W/fecha.git" && git remote add origin "$W/fecha.git" && git push -q origin develop main 2>/dev/null
git clone -q "$W/fecha.git" "$W/fecha-gh" 2>/dev/null
merge_gh() {  # merge_gh <branch> — o merge do Owner no GitHub
  ( cd "$W/fecha-gh" && git fetch -q origin && git checkout -q -B develop origin/develop \
    && git merge -q --no-ff -m "Merge $1" "origin/$1" && git push -q origin develop ) >/dev/null 2>&1; }
pr_aberta() {  # pr_aberta <título> [sem-merge] → TK e WT: G1–G7 no push, pr-open só local (como o /faber-pr)
  git checkout -q develop; run "$SH" $S/new-task.sh feature "$1"
  TK=$(printf '%s' "$OUT" | sed -n 's/^OK: \(TASK-[0-9]*\) criada.*/\1/p'); WT=$(printf '%s\n' "$OUT" | sed -n 's/^WORKTREE=//p')
  ( cd "$WT" && echo "$1" > "src-$TK.txt" && python3 - "faber/tasks/$TK/state.yaml" <<'PY'
import sys, yaml
p = sys.argv[1]; d = yaml.safe_load(open(p)); d["state"] = "ready-for-pr"
for g in ("G1", "G2", "G3", "G4", "G5", "G6", "G7"):
    d["gates"][g].update(status="approved", evidence="x", at="2026-01-01T00:00:00Z",
                         approver={"G1": "owner", "G6": "owner", "G3": "gate-check"}.get(g, "cto"))
yaml.safe_dump(d, open(p, "w"), allow_unicode=True, sort_keys=False)
PY
    git add -A && git commit -qm "feat: $1" && git push -q -u origin "feature/$TK" \
    && "$SH" $S/transition.sh "$TK" pr-open --pr 1 ) >/dev/null 2>&1
  [ "${2:-}" = sem-merge ] || merge_gh "feature/$TK"; git fetch -q origin; }
pr_aberta "Fecha antigo"
( cd "$WT" && "$SH" $S/gate-set.sh "$TK" G8 approved --by owner && "$SH" $S/gate-set.sh "$TK" G9 approved --by cto \
  && "$SH" $S/transition.sh "$TK" "done" ) >/dev/null 2>&1
caso "fechamento na feature/TASK-N: pr-open, G8, G9 e done só na branch local" "done 4" \
  "$(git show "feature/$TK:faber/tasks/$TK/state.yaml" | sed -n 's/^state: //p') $(git rev-list --count "origin/develop..feature/$TK")"
run "$SH" $S/worktree.sh clean "$TK"
{ [ $RC -eq 2 ] && has "recuso apagar" "$OUT" && git show-ref -q --verify "refs/heads/feature/$TK"; } \
  && ok "clean recusa apagar a feature com G8, G9 e done fora do trunk (exit 2, branch fica)" || bad "clean com commit local fora do trunk" "rc=$RC $OUT"
pr_aberta "Fecha do trunk"
( cd "$WT" && git fetch -q origin develop && git switch -q -c "docs/$TK-specs" origin/develop ) >/dev/null 2>&1
run "$SH" $S/worktree.sh clean "$TK"
{ [ $RC -eq 2 ] && has "transição ready-for-pr -> pr-open" "$OUT"; } \
  && ok "clean recusa: docs/ saída do trunk deixa o commit do pr-open só na feature" || bad "clean com docs/ saída do trunk" "rc=$RC $OUT"
pr_aberta "Fecha sem merge" sem-merge
( cd "$WT" && git fetch -q origin develop && git switch -q -c "docs/$TK-specs" && git merge -q --no-edit origin/develop ) >/dev/null 2>&1
run "$SH" $S/worktree.sh clean "$TK"
{ [ $RC -eq 2 ] && has "origin/feature/$TK tem commit fora de origin/develop" "$OUT" && git ls-remote -q --exit-code origin "feature/$TK" >/dev/null \
  && git show-ref -q --verify "refs/heads/feature/$TK"; } \
  && ok "clean recusa: docs/ criada sem o merge do Owner (exit 2, feature local e remota ficam)" || bad "clean sem merge do Owner" "rc=$RC $OUT"
pr_aberta "Fecha pela docs"
cd "$WT" || exit 1
negados=""
nega() { for m in "" bypassPermissions; do [ "$(h1 "$1" "$m")" != deny ] || negados="$negados [${m:-default}] $1;"; done; }
nega "git switch -c docs/$TK-specs"; git fetch -q origin develop; git switch -q -c "docs/$TK-specs"
FECHA_COMMIT="git add faber/tasks/$TK && git commit -m \"docs($TK): handoff and evidence\""   # o comando do faber-approve.md
for c in "git merge --no-edit origin/develop" "$FECHA_COMMIT" "git push -u origin docs/$TK-specs" "gh pr create --base develop --head docs/$TK-specs --title x --body y"; do nega "$c"; done
caso "H1 (default e bypass) não nega os comandos do fechamento no worktree" "" "$negados"
# o doc-writer de verdade: spec commitada, evidência e handoff gravados sem commit
( git merge -q --no-edit origin/develop \
  && "$SH" $S/gate-set.sh "$TK" G8 approved --by owner && mkdir -p specs && echo "# spec" > specs/b.md \
  && git add specs && git commit -qm "docs($TK): consolida" \
  && "$SH" $S/evidence.sh "$TK" specs-sync -- bash -c "git diff --stat origin/develop -- specs/" \
  && SL=$(cd "faber/tasks/$TK/evidence" && echo *-specs-sync.log) && handoff "$TK" 09 doc-writer "evidence/$SL" \
  && eval "$FECHA_COMMIT -q" && "$SH" $S/gate-set.sh "$TK" G9 approved --by cto \
  && "$SH" $S/transition.sh "$TK" "done" && git push -q -u origin "docs/$TK-specs" ) >/dev/null 2>&1
caso "sequência de fechamento na docs/TASK-N-specs sai 0" 0 "$?"
t "evidência do doc-writer depois do commit da spec mostra specs/b.md (diff contra o trunk)" grep -q 'specs/b.md' faber/tasks/$TK/evidence/*-specs-sync.log
run "$SH" $S/worktree.sh clean "$TK"                    # de dentro do worktree que ele remove
cd "$RF" || exit 1
{ [ $RC -eq 0 ] && ! git show-ref -q --verify "refs/heads/feature/$TK" && ! git ls-remote -q --exit-code origin "feature/$TK" >/dev/null \
  && git show-ref -q --verify "refs/heads/docs/$TK-specs" && [ ! -d "$WT" ]; } \
  && ok "clean (de dentro do worktree) apaga a feature local e remota; handoff e evidência commitados" || bad "clean depois da sequência nova" "rc=$RC $OUT"
merge_gh "docs/$TK-specs"; git fetch -q origin
t "PR de fechamento mergeada: trunk com state done, G8 e G9 approved, a spec e o handoff" eval "git show origin/develop:faber/tasks/$TK/state.yaml | python3 -c 'import sys,yaml; d=yaml.safe_load(sys.stdin); g=d[\"gates\"]; sys.exit(0 if d[\"state\"]==\"done\" and g[\"G8\"][\"status\"]==g[\"G9\"][\"status\"]==\"approved\" else 1)' && git cat-file -e origin/develop:specs/b.md && git cat-file -e origin/develop:faber/tasks/$TK/handoffs/09-doc-writer-to-cto.md"

# ── sobreposição: worktree.sh overlap (aviso, nunca trava) ─────────────────
echo "== sobreposição (worktree.sh overlap) =="
mexe() {  # mexe <título> <arquivo>… → TK na branch nova, arquivos commitados
  nova feature "$1"; shift; for f in "$@"; do mkdir -p "$(dirname "$f")"; echo "$TK" >> "$f"; done
  git add -A && git commit -qm "e2e: $TK mexe" >/dev/null; }
mexe "O1" src/a.js; O1=$TK
mexe "O2" src/a.js "dir/x y.txt"; O2=$TK
run "$SH" $S/worktree.sh overlap "$O2"
{ [ $RC -eq 0 ] && has "AVISO: $O2 e $O1 alteram os mesmos arquivos: src/a.js" "$OUT"; } && ok "overlap: mesma linha de src/a.js avisa ($O2 → $O1)" || bad "overlap $O2" "rc=$RC $OUT"
run "$SH" $S/worktree.sh overlap "$O1"
{ [ $RC -eq 0 ] && has "AVISO: $O1 e $O2" "$OUT"; } && ok "overlap: avisa no outro sentido ($O1 → $O2)" || bad "overlap $O1" "rc=$RC $OUT"
mexe "O3" src/c.js faber/tasks/comum.md; O3=$TK
run "$SH" $S/worktree.sh overlap "$O3"
{ [ $RC -eq 0 ] && [ -z "$OUT" ]; } && ok "overlap: arquivos disjuntos = silêncio" || bad "overlap disjunto" "rc=$RC $OUT"
mexe "O4" faber/tasks/comum.md; O4=$TK
run "$SH" $S/worktree.sh overlap "$O4"
{ [ $RC -eq 0 ] && [ -z "$OUT" ]; } && ok "overlap: só faber/tasks/** em comum = silêncio" || bad "overlap faber/tasks" "rc=$RC $OUT"
mexe "O5" "dir/x y.txt"; O5=$TK
run "$SH" $S/worktree.sh overlap "$O5"
{ [ $RC -eq 0 ] && has "$O2 alteram os mesmos arquivos: dir/x y.txt" "$OUT"; } && ok "overlap: arquivo com espaço no nome avisa" || bad "overlap com espaço" "rc=$RC $OUT"
mexe "O6" src/d.js; poe "$TK" "d['state']='cancelled'"
mexe "O7" src/d.js; O7=$TK
run "$SH" $S/worktree.sh overlap "$O7"
{ [ $RC -eq 0 ] && [ -z "$OUT" ]; } && ok "overlap: a outra demanda cancelled = silêncio" || bad "overlap cancelled" "rc=$RC $OUT"
setenv FABER_TRUNK=nao-existe
run "$SH" $S/worktree.sh overlap "$O7"
{ [ $RC -eq 0 ] && [ -z "$OUT" ]; } && ok "overlap: trunk inexistente = exit 0, silêncio" || bad "overlap sem trunk" "rc=$RC $OUT"
setenv FABER_TRUNK=develop
desenvolvida() {  # desenvolvida <TASK> — G1 aprovado e lint/build/test verdes: transição developed liberada
  poe "$1" "d['state']='in-development'; d['ui_impact']=False; d['gates']['G1'].update(status='approved', approver='owner', at='2026-01-01T00:00:00Z', evidence='x')"
  for s in lint build test; do "$SH" $S/evidence.sh "$1" "$s" -- true >/dev/null 2>&1; done; }
git checkout -q "feature/$O1"; desenvolvida "$O1"
run "$SH" $S/transition.sh "$O1" developed
{ [ $RC -eq 0 ] && has "AVISO: $O1 e $O2 alteram os mesmos arquivos" "$OUT"; } && ok "transition developed imprime o aviso de sobreposição e sai 0" || bad "transition developed com sobreposição" "rc=$RC $OUT"
git checkout -q "feature/$O2"; chmod -x $S/worktree.sh; desenvolvida "$O2"
run "$SH" $S/transition.sh "$O2" developed
{ [ $RC -eq 0 ] && ! has "AVISO: $O2" "$OUT" && has "agora em 'developed'" "$OUT"; } && ok "transition developed sai 0 com worktree.sh sem +x" || bad "transition com worktree.sh quebrado" "rc=$RC $OUT"
chmod +x $S/worktree.sh

# ── smoke pós-merge: FABER_CMD_SMOKE ao entrar em done ─────────────────────
echo "== smoke (FABER_CMD_SMOKE) =="
fechavel() {  # fechavel <smoke> → TK em pr-open, G1–G8 aprovados, FABER_CMD_SMOKE commitado
  nova feature "smoke $1"; setenv "FABER_CMD_SMOKE=$1"
  poe "$TK" "d['state']='pr-open'; d['pr']='1'; [d['gates'][g].update(status='approved', evidence='x', at='2026-01-01T00:00:00Z', approver={'G1':'owner','G6':'owner','G8':'owner','G3':'gate-check'}.get(g,'cto')) for g in ('G1','G2','G3','G4','G5','G6','G7','G8')]"
  git add faber/config/faber.env && git commit -qm "e2e: smoke $1" >/dev/null; }
smokelog() { ls faber/tasks/$TK/evidence/*-smoke.log 2>/dev/null | tail -1; }
fechavel ""
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 0 ] && [ -z "$(smokelog)" ] && ! has "smoke" "$OUT"; } && ok "smoke: chave vazia = nenhum log e nenhuma linha" || bad "smoke vazio" "rc=$RC $OUT"
fechavel "true"
run "$SH" $S/transition.sh "$TK" "done"
L=$(smokelog)
{ [ $RC -eq 0 ] && has "smoke: ok (evidence/${L##*/})" "$OUT" && grep -q '^# exit code:     0$' "$L" && grep -q '^# comando:       bash -c true$' "$L" \
  && git show --stat HEAD | grep -q -- "-smoke.log" && [ -z "$(git status --porcelain)" ]; } \
  && ok "smoke: true = log com cabeçalho no commit do done, 'smoke: ok', árvore limpa" || bad "smoke true" "rc=$RC log=$L $OUT $(git status --porcelain)"
fechavel "false"
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 0 ] && has "smoke: FALHOU" "$OUT" && has "AVISO: o smoke falhou" "$OUT" && yq "faber/tasks/$TK/state.yaml" "d['state']=='done'"; } \
  && ok "smoke: false = FALHOU e AVISO, exit 0, estado done" || bad "smoke false" "rc=$RC $OUT"
fechavel "comando-que-nao-existe-e2e"
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 0 ] && has "smoke: FALHOU" "$OUT" && grep -q '^# exit code:     127$' "$(smokelog)"; } \
  && ok "smoke: comando inexistente = exit 127, FALHOU, done segue" || bad "smoke inexistente" "rc=$RC $OUT"
fechavel "echo ok | grep ok"
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 0 ] && has "smoke: ok" "$OUT"; } && ok "smoke: comando com pipe = ok" || bad "smoke com pipe" "rc=$RC $OUT"
fechavel "true"; sed -i.bak '/^FABER_CMD_SMOKE=/d' faber/config/faber.env && rm -f faber/config/faber.env.bak
git add faber/config/faber.env && git commit -qm "e2e: faber.env sem FABER_CMD_SMOKE" >/dev/null
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 0 ] && ! has "unbound" "$OUT" && ! has "smoke" "$OUT" && yq "faber/tasks/$TK/state.yaml" "d['state']=='done'"; } \
  && ok "smoke: faber.env sem a chave (projeto atualizado) = done sai 0, sem linha de smoke" || bad "smoke sem a chave" "rc=$RC $OUT"
fechavel "true"; poe "$TK" "d['state']='intake'"
run "$SH" $S/transition.sh "$TK" specifying
{ [ $RC -eq 0 ] && [ -z "$(smokelog)" ] && ! has "smoke" "$OUT"; } && ok "smoke: transição para outro estado não roda" || bad "smoke fora do done" "rc=$RC $OUT"
fechavel "true"; poe "$TK" "d['gates']['G8'].update(status='pending', approver=None)"
run "$SH" $S/transition.sh "$TK" "done"
{ [ $RC -eq 1 ] && [ -z "$(smokelog)" ] && ! has "smoke" "$OUT"; } && ok "smoke: done barrado pelo gate-check (G8 pendente) não roda" || bad "smoke com done barrado" "rc=$RC $OUT"

# ── textos das entregas: proposta de convenção e PRD ───────────────────────
echo "== textos =="
LG="$RAIZ/plugins/faber/kit/lang"
for L in pt-BR en; do
  t "$L: convention-proposal no doc-writer.md e no faber-approve.md" grep -q 'convention-proposal' "$LG/$L/.claude/agents/doc-writer.md" "$LG/$L/.claude/commands/faber-approve.md"
  t "$L: faber-approve.md commita handoff e evidência do doc-writer com o comando que o e2e roda" grep -qF 'git add faber/tasks/TASK-XXX && git commit -m "docs(TASK-XXX): handoff and evidence"' "$LG/$L/.claude/commands/faber-approve.md"
  t "$L: doc-writer.md mede a consolidação contra o trunk" grep -qF 'git diff --stat origin/@@FABER_TRUNK@@ -- @@FABER_SPECS_DIR@@/' "$LG/$L/.claude/agents/doc-writer.md"
  t "$L: faber-approve.md manda a docs/TASK-XXX-specs sair da feature (sem origin/<trunk> no switch)" eval "grep -q 'git switch -c docs/TASK-XXX-specs' '$LG/$L/.claude/commands/faber-approve.md' && ! grep -q 'git switch -c docs/TASK-XXX-specs origin/' '$LG/$L/.claude/commands/faber-approve.md'"
done
t "pt-BR: Hipótese e Depende de no prd.template.md e no prd-brd-guide.md" eval "for f in prd.template.md prd-brd-guide.md; do grep -q 'Hipótese' '$LG/pt-BR/faber/templates/'\$f && grep -qi 'depende' '$LG/pt-BR/faber/templates/'\$f || exit 1; done && grep -q 'Depende de' '$LG/pt-BR/faber/templates/prd.template.md'"
t "en: Hypothesis e Depends on no prd.template.md e no prd-brd-guide.md" eval "for f in prd.template.md prd-brd-guide.md; do grep -qi 'hypothesis' '$LG/en/faber/templates/'\$f && grep -qi 'depends on' '$LG/en/faber/templates/'\$f || exit 1; done"
caso "prd.template.md: mesmo número de títulos '## ' nos dois idiomas" "$(grep -c '^## ' "$LG/pt-BR/faber/templates/prd.template.md")" "$(grep -c '^## ' "$LG/en/faber/templates/prd.template.md")"
for L in pt-BR en; do
  caso "$L: roadmap (§11) com 4 colunas no cabeçalho, separador e linha" "5 5 5" "$(awk '/^## 11\./{f=1;next} /^## /{f=0} f && /^\|/{l=$0; gsub(/\\\|/,"",l); n=gsub(/\|/,"",l); printf "%s%d", (c++?" ":""), n}' "$LG/$L/faber/templates/prd.template.md")"
done

echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
