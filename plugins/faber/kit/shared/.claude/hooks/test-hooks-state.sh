#!/bin/bash
# test-hooks-state.sh — Evidência executável dos hooks que guardam o estado da
# demanda: H2 (edição direta do state.yaml), H5 (handoff → invocations, base
# do limite de repetições), H4 (commit emendado) e H8 (aviso de conversa cara,
# com transcritos sintéticos). Repo-sandbox descartável;
# compara o obtido com o esperado. Uso:
#   /bin/bash test-hooks-state.sh [/caminho/para/.claude/hooks]
set -u
HOOKS_DIR="${1:-$(cd "$(dirname "$0")" && pwd)}"
H2="$HOOKS_DIR/h2-write-guard.sh"
H4="$HOOKS_DIR/h4-commit-msg.sh"
H5="$HOOKS_DIR/h5-handoff-check.sh"
H8="$HOOKS_DIR/h8-context-cost.sh"
[ -f "$H2" ] && [ -f "$H4" ] && [ -f "$H5" ] && [ -f "$H8" ] && [ -f "$HOOKS_DIR/faber_config.py" ] || { echo "hooks/faber_config.py não encontrados em $HOOKS_DIR"; exit 1; }
SH="${BASH:-bash}"

SB=$(mktemp -d)
trap 'rm -rf "$SB"' EXIT
git -C "$SB" init -q -b "feature/TASK-7"
git -C "$SB" config user.email t@t && git -C "$SB" config user.name t
mkdir -p "$SB/faber/config" "$SB/src"
printf 'FABER_OWNER="owner"\nFABER_OWNER_NAME="Owner"\n' > "$SB/faber/config/faber.env"
echo "a" > "$SB/src/a.txt"

demanda() {  # demanda <pasta-base> <TASK-N> — pasta + state.yaml como o new-task.sh entrega
  mkdir -p "$1/$2/handoffs" "$1/$2/evidence"
  echo "log ok" > "$1/$2/evidence/01-test.log"
  echo "spec v1" > "$1/$2/spec.md"
  cat > "$1/$2/state.yaml" <<EOF
task: $2
issue: 7
title: "Demanda de teste"
type: feature
branch: feature/$2
pr: null
related_to: null
discovery:
  required: false
ui_impact: null
lane: full
lane_size: null
state: intake
blocking: null
created_at: "2026-01-01T10:00:00-03:00"
updated_at: "2026-01-01T10:00:00-03:00"
history: []
gates:
  G1: { name: ready-for-development, status: pending, approver: null, at: null, evidence: null, note: null }
  G6: { name: my-review, status: pending, approver: null, at: null, evidence: null, note: null }
workflow_unlock: null
invocations: []
EOF
}
TASKS="$SB/faber/tasks"; DEM="$TASKS/TASK-7"; ST="$DEM/state.yaml"
demanda "$TASKS" TASK-7
git -C "$SB" add -A && git -C "$SB" commit -qm "chore: base TASK-7"

PASS=0; FAIL=0
caso() {  # caso <nome> <esperado> <obtido>
  local st
  if [ "$3" = "$2" ]; then PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-58s esperado=%-5s obtido=%s\n' "$st" "$1" "$2" "$3"
}
# MODO = permission_mode da sessão no JSON do hook (vazio = campo ausente)
MODO=""
# json <Write|Edit|MultiEdit> <path> <args…>: Write <content> · Edit <old> <new> [all] · MultiEdit <old> <new> [<old> <new>…]
json() {
  python3 - "$SB" "$MODO" "$@" <<'PY'
import json, sys
cwd, modo, tool, path, *a = sys.argv[1:]
if tool == "Write":
    ti = {"content": a[0]}
elif tool == "Edit":
    ti = {"old_string": a[0], "new_string": a[1], "replace_all": len(a) > 2}
else:
    ti = {"edits": [{"old_string": a[i], "new_string": a[i + 1]} for i in range(0, len(a), 2)]}
ti["file_path"] = path
d = {"tool_name": tool, "tool_input": ti, "cwd": cwd}
if modo:
    d["permission_mode"] = modo
print(json.dumps(d))
PY
}
h2() {  # h2 <args do json> → deny|ask|allow|pass
  json "$@" | "$SH" "$H2" 2>/dev/null | python3 -c 'import sys,json
try: print(json.load(sys.stdin)["hookSpecificOutput"]["permissionDecision"])
except Exception: print("pass")'
}
bloqueia() {  # stdin = saída de hook PostToolUse/SubagentStop → block|pass
  python3 -c 'import sys,json
try: print(json.load(sys.stdin).get("decision") or "pass")
except Exception: print("pass")'
}

echo "== H2 — state.yaml: o que pode mudar por edição direta =="
caso "Edit ui_impact null -> true"                     pass "$(h2 Edit "$ST" 'ui_impact: null' 'ui_impact: true')"
caso "Edit discovery.required false -> true"           pass "$(h2 Edit "$ST" 'required: false' 'required: true')"
caso "Edit pr null -> 12"                              pass "$(h2 Edit "$ST" 'pr: null' 'pr: 12')"
caso "Edit related_to null -> TASK-3"                  pass "$(h2 Edit "$ST" 'related_to: null' 'related_to: TASK-3')"
caso "MultiEdit ui_impact + pr"                        pass "$(h2 MultiEdit "$ST" 'ui_impact: null' 'ui_impact: false' 'pr: null' 'pr: 12')"
caso "Write com o mesmo conteúdo + comentário + pr"    pass "$(h2 Write "$ST" "# nota
$(sed 's/^pr: null/pr: 12/' "$ST")")"
caso "Edit com old_string ausente (a ferramenta falha)" pass "$(h2 Edit "$ST" 'status: aprovado' 'status: approved')"
caso "Write de outro arquivo novo na pasta da demanda"  pass "$(h2 Write "$DEM/notas.md" 'gates: x')"

echo "== H2 — state.yaml: o que só os scripts mudam =="
G1P='G1: { name: ready-for-development, status: pending, approver: null, at: null'
G1A='G1: { name: ready-for-development, status: approved, approver: owner, at: "2026-01-02T10:00:00-03:00"'
caso "Edit aprova G1 (gate humano) à mão"              deny "$(h2 Edit "$ST" "$G1P" "$G1A")"
caso "motivo aponta gate-set/transition/workflow-unlock" 3 "$(json Edit "$ST" "$G1P" "$G1A" | "$SH" "$H2" 2>/dev/null | grep -o -e 'gate-set\.sh' -e 'transition\.sh' -e 'workflow-unlock\.sh' | sort -u | wc -l | tr -d ' ')"
caso "Edit replace_all pending -> approved"            deny "$(h2 Edit "$ST" 'status: pending' 'status: approved' all)"
caso "Edit state intake -> done"                       deny "$(h2 Edit "$ST" 'state: intake' 'state: done')"
caso "Edit history"                                    deny "$(h2 Edit "$ST" 'history: []' 'history: [{from_state: intake, to_state: done}]')"
caso "Edit invocations"                                deny "$(h2 Edit "$ST" 'invocations: []' 'invocations: [{agent: qa, input: x}]')"
caso "Edit lane full -> fast"                           deny "$(h2 Edit "$ST" 'lane: full' 'lane: fast')"
caso "Edit lane_size"                                  deny "$(h2 Edit "$ST" 'lane_size: null' 'lane_size: {planned: {lines: 1}}')"
caso "motivo de lane/lane_size cita lane.sh"           sim "$(json Edit "$ST" 'lane: full' 'lane: fast' | "$SH" "$H2" 2>/dev/null | grep -q 'faber/scripts/lane\.sh (lane, lane_size)' && echo sim)"
caso "Edit workflow_unlock"                            deny "$(h2 Edit "$ST" 'workflow_unlock: null' 'workflow_unlock: {authorized: true, by: owner}')"
caso "Edit title"                                      deny "$(h2 Edit "$ST" 'Demanda de teste' 'Outra')"
caso "Edit acrescenta chave de topo nova"              deny "$(h2 Edit "$ST" 'invocations: []' 'invocations: []
aprovado: true')"
caso "Edit repete a chave gates no fim (última vence)" deny "$(h2 Edit "$ST" 'invocations: []' 'invocations: []
gates: {}')"
caso "MultiEdit ui_impact + gate"                      deny "$(h2 MultiEdit "$ST" 'ui_impact: null' 'ui_impact: true' "$G1P" "$G1A")"
caso "Write regrava com gate aprovado"                 deny "$(h2 Write "$ST" "$(sed 's/status: pending/status: approved/' "$ST")")"
caso "Write regrava sem a chave gates"                 deny "$(h2 Write "$ST" "$(grep -v '^gates:\|^  G' "$ST")")"
caso "Edit que deixa o YAML inválido"                  deny "$(h2 Edit "$ST" 'pr: null' 'pr: [1, 2')"
caso "Write que não é mapeamento YAML"                 deny "$(h2 Write "$ST" '- so uma lista')"
caso "Write cria state.yaml novo (só o new-task.sh)"   deny "$(h2 Write "$TASKS/TASK-8/state.yaml" 'task: TASK-8')"
caso "Edit cria state.yaml novo (old_string vazio)"    deny "$(h2 Edit "$TASKS/TASK-8/state.yaml" '' 'task: TASK-8')"
caso "Edit aprova G1 por STATE.YAML (macOS: mesmo arquivo)" deny "$(h2 Edit "$DEM/STATE.YAML" "$G1P" "$G1A")"
caso "Edit aprova G1 por Faber/Tasks/ (idem)"          deny "$(h2 Edit "$SB/Faber/Tasks/TASK-7/state.yaml" "$G1P" "$G1A")"

echo "== H2 — state.yaml dentro de .claude/worktrees/ =="
WT="$SB/.claude/worktrees/TASK-7/faber/tasks"
demanda "$WT" TASK-7
caso "worktree: Edit ui_impact"                        pass "$(h2 Edit "$WT/TASK-7/state.yaml" 'ui_impact: null' 'ui_impact: true')"
caso "worktree: Edit aprova G1 à mão"                  deny "$(h2 Edit "$WT/TASK-7/state.yaml" "$G1P" "$G1A")"
caso "worktree: Write cria state.yaml novo"            deny "$(h2 Write "$WT/TASK-8/state.yaml" 'task: TASK-8')"
rm -rf "$SB/.claude"

echo "== H2 — state.yaml em modo bypass (nega igual) =="
MODO="bypassPermissions"
caso "bypass: Edit ui_impact"                          pass "$(h2 Edit "$ST" 'ui_impact: null' 'ui_impact: true')"
caso "bypass: Edit aprova G1 à mão"                    deny "$(h2 Edit "$ST" "$G1P" "$G1A")"
caso "bypass: Write cria state.yaml novo"              deny "$(h2 Write "$TASKS/TASK-8/state.yaml" 'task: TASK-8')"
MODO=""

echo "== H5 — handoff válido registra a invocação com assinatura do conteúdo =="
handoff() {  # handoff <pasta-da-demanda> <NN> [evidência] — os anteriores ficam 2 min mais velhos
  python3 -c 'import os,sys,time; [os.utime(p, (time.time() - 120,) * 2) for p in sys.argv[1:]]' "$1"/handoffs/*.md 2>/dev/null
  cat > "$1/handoffs/$2-senior-developer-to-cto.md" <<EOF
# Handoff — $(basename "$1") · senior-developer → cto

\`\`\`yaml
task: $(basename "$1")
from_agent: senior-developer
to_agent: cto
suggested_state: developed
inputs_consumed: [spec.md, src/a.txt, "conversa com o owner"]
outputs_produced: [src/a.txt]
evidence: [${3:-evidence/01-test.log}]
open_issues: []
\`\`\`
EOF
}
h5() {  # h5 [transcrição do subagente] → block|pass
  python3 -c 'import json,sys
d = {"hook_event_name": "SubagentStop", "cwd": sys.argv[1]}
if len(sys.argv) > 2: d["agent_transcript_path"] = sys.argv[2]
print(json.dumps(d))' "$SB" "$@" | "$SH" "$H5" 2>/dev/null | bloqueia
}
inv() {  # inv <expressão sobre i = invocations da TASK-7> [argumento → sys.argv[3]]
  python3 -c 'import sys,yaml
i = yaml.safe_load(open(sys.argv[1])).get("invocations") or []
print(eval(sys.argv[2]))' "$ST" "$@" 2>&1 | tail -1
}
h8() { python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest()[:8])' "$1"; }
assinatura() { printf 'spec.md@%s, src/a.txt@%s, conversa com o owner' "$(h8 "$DEM/spec.md")" "$(h8 "$SB/src/a.txt")"; }

handoff "$DEM" 01
A1=$(assinatura)
caso "handoff válido não bloqueia"                     pass "$(h5)"
caso "invocations ganha 1 registro"                    1 "$(inv 'len(i)')"
caso "agent vem de from_agent"                         senior-developer "$(inv 'i[0].get("agent")')"
caso "input = caminho@sha8 (demanda e raiz) + texto"   "$A1" "$(inv 'i[0].get("input")')"
caso "log.md: from_agent e suggested_state certos"     1 "$(grep -c 'from_agent=senior-developer, suggested_state=developed' "$DEM/log.md" 2>/dev/null)"
caso "mesmo handoff de novo não duplica"               1 "$(h5 >/dev/null; inv 'len(i)')"
handoff "$DEM" 02; h5 >/dev/null
handoff "$DEM" 03; h5 >/dev/null
caso "3 rodadas, mesmas entradas e conteúdo: 3 iguais" 3 "$(inv 'sum(1 for x in i if (x.get("agent"), x.get("input")) == ("senior-developer", sys.argv[3]))' "$A1")"
echo "spec v2 (review pediu mudança)" > "$DEM/spec.md"
handoff "$DEM" 04; h5 >/dev/null
caso "entrada mudou de conteúdo: assinatura nova"      "$(assinatura)" "$(inv 'i[3].get("input")')"
caso "assinatura nova difere da anterior"              True "$(inv 'i[3].get("input") != i[0].get("input")')"

echo "== H5 — handoff inválido bloqueia e não registra =="
handoff "$DEM" 05 evidence/99-nao-existe.log
caso "evidência inexistente bloqueia"                  block "$(h5)"
caso "handoff inválido não entra em invocations"       4 "$(inv 'len(i)')"
handoff "$DEM" 05
grep -v '^from_agent:' "$DEM/handoffs/05-senior-developer-to-cto.md" > "$DEM/h.tmp" && mv "$DEM/h.tmp" "$DEM/handoffs/05-senior-developer-to-cto.md"
caso "from_agent ausente bloqueia"                     block "$(h5)"
handoff "$DEM" 05
grep -v '^inputs_consumed:' "$DEM/handoffs/05-senior-developer-to-cto.md" > "$DEM/h.tmp" && mv "$DEM/h.tmp" "$DEM/handoffs/05-senior-developer-to-cto.md"
caso "inputs_consumed ausente bloqueia"                block "$(h5)"
caso "bloqueio cita o modelo de handoff"               sim "$(printf '{"hook_event_name":"SubagentStop","cwd":"%s"}' "$SB" | "$SH" "$H5" 2>/dev/null | grep -q 'faber/templates/handoff.template.md' && echo sim)"
rm -f "$DEM/handoffs/05-senior-developer-to-cto.md"

echo "== H5 — fora de branch de demanda: vale a transcrição, depois o mais recente =="
git -C "$SB" checkout -q -b develop
demanda "$TASKS" TASK-9
handoff "$DEM" 06
handoff "$TASKS/TASK-9" 01 evidence/99-nao-existe.log     # mais recente, inválido, de OUTRA demanda
TR="$SB/subagente.jsonl"
echo '{"type":"user","message":"leia faber/tasks/TASK-7/spec.md e grave faber/tasks/TASK-7/handoffs/06-senior-developer-to-cto.md"}' > "$TR"
caso "transcrição cita só TASK-7: valida o da TASK-7"  pass "$(h5 "$TR")"
caso "…e registra a invocação da TASK-7"               5 "$(inv 'len(i)')"
caso "sem transcrição: vale o mais recente (TASK-9)"   block "$(h5)"

echo "== H5 — em branch de demanda, a demanda vem da branch, não da data nem da transcrição =="
git -C "$SB" checkout -q feature/TASK-7
# como depois de integrar o trunk: o handoff da TASK-9 fica com data de agora
handoff "$TASKS/TASK-9" 02
echo 'faber/tasks/TASK-7/spec.md; conflito em faber/tasks/TASK-9/log.md' > "$TR"
A9=$(cat "$TASKS/TASK-9/state.yaml" "$TASKS/TASK-9/log.md" 2>/dev/null); N=$(inv 'len(i)')
caso "transcrição cita as duas: valida"                pass "$(h5 "$TR")"
caso "sem transcrição: valida"                         pass "$(h5)"
caso "a TASK-9 fica intacta"                           "$A9" "$(cat "$TASKS/TASK-9/state.yaml" "$TASKS/TASK-9/log.md" 2>/dev/null)"
handoff "$DEM" 06b
git -C "$SB" add -A && git -C "$SB" commit -qm "chore: handoff commitado antes da parada"
caso "handoff novo já commitado: valida"               pass "$(h5 "$TR")"
caso "…e registra a invocação"                         "$((N + 1))" "$(inv 'len(i)')"
git -C "$SB" add -A && git -C "$SB" commit -qm "chore: invocação registrada"
caso "segunda parada com o mesmo handoff: valida"      pass "$(h5 "$TR")"
caso "…e a árvore continua limpa (log.md inclusive)"   "" "$(git -C "$SB" status --porcelain)"

echo "== H5 — model da transcrição e lane do state entram na invocação =="
handoff "$DEM" 07
caso "transcrição sem model: valida"                   pass "$(h5 "$TR")"
caso "sem model, sem a chave model"                    False "$(inv '"model" in i[-1]')"
caso "lane full no state: lane full"                   full "$(inv 'i[-1].get("lane")')"
sed 's/^lane: full/lane: fast/' "$ST" > "$ST.tmp" && mv "$ST.tmp" "$ST"
handoff "$DEM" 08
printf '%s\n' '{"type":"assistant","message":{"model":"claude-opus-4-1","content":"faber/tasks/TASK-7/"}}' \
  '{"type":"assistant","message":{"model": "claude-sonnet-4-5","content":"faber/tasks/TASK-7/handoffs/08"}}' \
  '{"type":"assistant","message":{"model":"<synthetic>"}}' > "$TR"
caso "transcrição com model: valida"                   pass "$(h5 "$TR")"
caso "model = o último claude-… da transcrição"        claude-sonnet-4-5 "$(inv 'i[-1].get("model")')"
caso "lane vem do state (fast)"                        fast "$(inv 'i[-1].get("lane")')"

echo "== H5 — falha no meio da gravação não trunca o state.yaml =="
mkdir -p "$SB/.sc"     # sitecustomize: safe_dump escreve um pedaço e quebra
cat > "$SB/.sc/sitecustomize.py" <<'PY'
import yaml
def quebra(dados, stream=None, **kw):
    if stream is not None:
        stream.write("task: partial\n")
    raise RuntimeError("safe_dump quebrado de propósito")
yaml.safe_dump = quebra
PY
handoff "$DEM" 09
ANTES=$(h8 "$ST"); N=$(inv 'len(i)')
RC=$(printf '{"hook_event_name":"SubagentStop","cwd":"%s","agent_transcript_path":"%s"}' "$SB" "$TR" \
     | PYTHONPATH="$SB/.sc" "$SH" "$H5" >/dev/null 2>&1; echo $?)
caso "safe_dump quebrado: H5 sai 0"                    0 "$RC"
caso "safe_dump quebrado: state.yaml intacto"          "$ANTES" "$(h8 "$ST")"
caso "safe_dump quebrado: invocations igual"           "$N" "$(inv 'len(i)')"

echo "== H4 — commit emendado também é validado =="
h4() {  # h4 <comando> → block|pass
  python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]},"cwd":sys.argv[2]}))' "$1" "$SB" \
    | "$SH" "$H4" 2>/dev/null | bloqueia
}
git -C "$SB" commit -q --allow-empty -m "mensagem fora do padrao"
caso "commit fora do padrão bloqueia"                  block "$(h4 'git commit -m "mensagem fora do padrao"')"
git -C "$SB" commit -q --allow-empty --amend -m "ainda fora do padrao"
caso "--amend ainda fora do padrão bloqueia"           block "$(h4 'git commit --amend -m "ainda fora do padrao"')"
git -C "$SB" commit -q --allow-empty --amend -m "fix(core): corrige sem citar a demanda"
caso "--amend sem a referência TASK-7 bloqueia"        block "$(h4 'git commit --amend -m "fix(core): corrige sem citar a demanda"')"
git -C "$SB" commit -q --allow-empty --amend -m "fix(core): corrige (TASK-7)"
caso "--amend no padrão passa"                         pass "$(h4 'git commit --amend -m "fix(core): corrige (TASK-7)"')"


echo "== H8 — aviso de conversa cara (Stop) =="
mkdir -p "$SB/tmp8"
tr8() {  # tr8 <arquivo> <tokens da conversa principal> [sub:N | zero | longe]
  python3 - "$@" <<'PY'
import json, sys
arq, t = sys.argv[1], int(sys.argv[2])
extra = sys.argv[3] if len(sys.argv) > 3 else ""
def asst(n, lado=False):
    return {"type": "assistant", "isSidechain": lado, "message": {"usage": {
        "input_tokens": 2, "cache_creation_input_tokens": 100,
        "cache_read_input_tokens": n - 102, "output_tokens": 50}}}
linhas = [{"type": "user", "isSidechain": False, "message": {"content": "oi"}}, asst(t)]
if extra.startswith("sub:"):
    linhas.append(asst(int(extra[4:]), True))
elif extra == "zero":
    linhas.append({"type": "assistant", "isSidechain": False, "message": {"usage": {
        "input_tokens": 0, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0}}})
elif extra == "longe":       # a mensagem com usage fica antes dos últimos 200 KB
    linhas += [{"type": "user", "isSidechain": False, "message": {"content": "x" * 1000}}] * 260
open(arq, "w").write("".join(json.dumps(l) + "\n" for l in linhas))
PY
}
h8cc() {  # h8cc <session_id> <transcrito> [cwd] → calado | texto do systemMessage (+ rc=N se ≠ 0)
  local out rc
  out=$(python3 -c 'import json,sys; print(json.dumps({"hook_event_name": "Stop", "session_id": sys.argv[1],
    "transcript_path": sys.argv[2], "cwd": sys.argv[3], "stop_hook_active": False}))' "$1" "$2" "${3:-$SB}" \
    | env -u CLAUDE_PROJECT_DIR TMPDIR="$SB/tmp8" "$SH" "$H8" 2>&1); rc=$?
  if [ -z "$out" ]; then out=calado; else
    out=$(printf '%s' "$out" | python3 -c 'import sys,json
try: print(json.load(sys.stdin)["systemMessage"])
except Exception: print("saida-invalida")'); fi
  [ "$rc" -eq 0 ] || out="$out rc=$rc"
  printf '%s' "$out"
}
aviso_pt() { printf 'Esta conversa está com ~%s mil tokens. Se for voltar depois de 1 hora, abra uma sessão nova e rode /faber-resume: sai mais barato.' "$1"; }
T8="$SB/transcrito.jsonl"
tr8 "$T8" 100000; caso "abaixo do limite (100 mil): calado"            calado "$(h8cc s1 "$T8")"
tr8 "$T8" 150000; caso "exatamente 150 mil (não passou): calado"       calado "$(h8cc s12 "$T8")"
tr8 "$T8" 150001; caso "150.001 (passou): avisa"                       "$(aviso_pt 150)" "$(h8cc s13 "$T8")"
tr8 "$T8" 160000; caso "cruzou 150 mil: avisa"                         "$(aviso_pt 160)" "$(h8cc s1 "$T8")"
tr8 "$T8" 190000; caso "mesma faixa (190 mil): calado"                 calado "$(h8cc s1 "$T8")"
tr8 "$T8" 201000; caso "+50 mil (201 mil): avisa de novo"              "$(aviso_pt 201)" "$(h8cc s1 "$T8")"
caso "outra sessão no mesmo ponto: avisa (faixa por session_id)"       "$(aviso_pt 201)" "$(h8cc s2 "$T8")"
tr8 "$T8" 100000 sub:400000; caso "subagente (isSidechain) não conta"  calado "$(h8cc s3 "$T8")"
tr8 "$T8" 160000 zero; caso "usage zerado no fim: usa a anterior"      "$(aviso_pt 160)" "$(h8cc s4 "$T8")"
tr8 "$T8" 300000 longe; caso "só lê os últimos ~200 KB"                calado "$(h8cc s5 "$T8")"
caso "transcrito ausente: sai 0 calado"                                calado "$(h8cc s6 "$SB/nao-existe.jsonl")"
printf 'isto não é json\n{"type": "assistant", "message": {"usage": \n' > "$T8"
caso "transcrito quebrado: sai 0 calado"                               calado "$(h8cc s7 "$T8")"
caso "entrada (stdin) não é JSON: sai 0 calado"                        "rc=0" "$(echo 'nao e json' | env -u CLAUDE_PROJECT_DIR TMPDIR="$SB/tmp8" "$SH" "$H8" 2>&1; echo "rc=$?")"
NC=$(mktemp -d); tr8 "$T8" 300000
caso "sem faber.env (não é projeto Faber): calado"                     calado "$(h8cc s8 "$T8" "$NC")"
rm -rf "$NC"
cp "$SB/faber/config/faber.env" "$SB/faber.env.bak"
echo 'FABER_CONTEXT_WARN_TOKENS="0"' >> "$SB/faber/config/faber.env"
caso "FABER_CONTEXT_WARN_TOKENS=0 desliga"                             calado "$(h8cc s9 "$T8")"
cp "$SB/faber.env.bak" "$SB/faber/config/faber.env"
printf 'FABER_LANG="en"\nFABER_CONTEXT_WARN_TOKENS="250000"\n' >> "$SB/faber/config/faber.env"
tr8 "$T8" 200000; caso "limite do env (250 mil): 200 mil fica calado"  calado "$(h8cc s11 "$T8")"
tr8 "$T8" 300000
caso "FABER_LANG=en e limite 250 mil: aviso em inglês"                 "This conversation is at ~300k tokens. If you will come back after 1 hour, open a new session and run /faber-resume: it costs less." "$(h8cc s10 "$T8")"
cp "$SB/faber.env.bak" "$SB/faber/config/faber.env"

echo "== H6 — autoteste de H1/H2 no SessionStart (cópia dos hooks, projeto sem demanda ativa) =="
D6=$(mktemp -d); P6="$D6/proj"
git init -q -b main "$P6" && mkdir -p "$P6/faber/config" && cp "$SB/faber.env.bak" "$P6/faber/config/faber.env"
ST6="$HOOKS_DIR/../settings.json"     # o settings.json que o kit instala (H1 e H2 ligados)
mkdir -p "$P6/.claude" "$SB/.claude" && cp "$ST6" "$P6/.claude/settings.json" && cp "$ST6" "$SB/.claude/settings.json"
hk() {  # hk <nome> → cópia dos hooks em $D6/<nome>
  cp -Rp "$HOOKS_DIR" "$D6/$1" && printf '%s' "$D6/$1"
}
h6() {  # h6 <hooks> <cwd> [permission_mode] → stdout do H6; grava a duração em $D6/tempo
  env -u CLAUDE_PROJECT_DIR python3 - "$SH" "$1/h6-contexto.sh" "$2" "$D6/tempo" "${3:-}" <<'PY'
import json, subprocess, sys, time
sh, h6, cwd, tf, modo = sys.argv[1:]
t = time.time()
d = {"hook_event_name": "SessionStart", "source": "startup", "cwd": cwd}
if modo: d["permission_mode"] = modo
r = subprocess.run([sh, h6], input=json.dumps(d), capture_output=True, text=True)
open(tf, "w").write(f"{time.time() - t:.2f}")
sys.stdout.write(r.stdout)
PY
}
OK6=$(hk ok)
B6=$(h6 "$OK6" "$P6" | wc -c | tr -d ' '); T6=$(cat "$D6/tempo")
echo "   tempo do H6 sadio: ${T6}s (meta 1 s; só informa: com a máquina carregada o tempo não diz nada)"
caso "sadio, sem demanda ativa: 0 bytes"                 0 "$B6"
S6=$(h6 "$OK6" "$SB")
caso "sadio, com demanda ativa: contexto sem AUTOTESTE" sim "$(printf '%s' "$S6" | grep -q 'demandas ativas' && ! printf '%s' "$S6" | grep -q AUTOTESTE && echo sim)"
H=$(hk h1mudo); printf '#!/bin/bash\nexit 0\n' > "$H/h1-bash-guard.sh"
caso "H1 trocado por exit 0: aviso cita h1-bash-guard.sh" sim "$(h6 "$H" "$P6" | grep 'AUTOTESTE' | grep -q 'h1-bash-guard.sh em .git push' && echo sim)"
H=$(hk h1nega); printf '#!/bin/bash\necho %s\n' "'{\"hookSpecificOutput\": {\"hookEventName\": \"PreToolUse\", \"permissionDecision\": \"deny\", \"permissionDecisionReason\": \"x\"}}'" > "$H/h1-bash-guard.sh"
caso "H1 que nega tudo: aviso cita git status"          sim "$(h6 "$H" "$P6" | grep 'AUTOTESTE' | grep -q "'git status': esperado pass, obtido deny" && echo sim)"
H=$(hk h1lento); printf '#!/bin/bash\nexec sleep 8\n' > "$H/h1-bash-guard.sh"
caso "H1 que estoura o tempo (máquina carregada): sem AUTOTESTE" 0 "$(h6 "$H" "$P6" | wc -c | tr -d ' ')"
H=$(hk h1bypass); mv "$H/h1-bash-guard.sh" "$H/h1-real.sh"
printf '#!/bin/bash\nIN=$(cat)\ncase "$IN" in (*bypassPermissions*) echo %s ;; (*) printf "%%s" "$IN" | "$(dirname "$0")/h1-real.sh" ;; esac\n' \
  "'{\"hookSpecificOutput\": {\"hookEventName\": \"PreToolUse\", \"permissionDecision\": \"deny\", \"permissionDecisionReason\": \"x\"}}'" > "$H/h1-bash-guard.sh"
chmod +x "$H/h1-bash-guard.sh"
caso "H1 que nega tudo só em bypass: default calado, bypass cita git status" "0 sim" \
  "$(h6 "$H" "$P6" | wc -c | tr -d ' ') $(h6 "$H" "$P6" bypassPermissions | grep 'AUTOTESTE' | grep -q "'git status': esperado pass, obtido deny" && echo sim)"
H=$(hk h2semx); chmod -x "$H/h2-write-guard.sh"
caso "H2 sem +x: aviso cita h2-write-guard.sh"          sim "$(h6 "$H" "$P6" | grep 'AUTOTESTE' | grep -q 'h2-write-guard.sh em .faber/tasks/TASK-0/state.yaml' && echo sim)"
H=$(hk cfgquebrado); echo 'def (' >> "$H/faber_config.py"
caso "faber_config.py com erro de sintaxe: avisa"        sim "$(h6 "$H" "$P6" | grep 'AUTOTESTE' | grep -q 'faber_config.py não importa' && echo sim)"
liga6() {  # liga6 <python sobre a lista p = hooks.PreToolUse> → reescreve o settings.json de $P6
  python3 - "$ST6" "$P6/.claude/settings.json" "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); p = d["hooks"]["PreToolUse"]
exec(sys.argv[3])
d["hooks"]["PreToolUse"] = p; json.dump(d, open(sys.argv[2], "w"))
PY
}
liga6 'p = [e for e in p if e["matcher"] != "Bash"]'
caso "settings.json sem o H1 no Bash: aviso cita h1"     sim "$(h6 "$OK6" "$P6" | grep 'AUTOTESTE' | grep -q 'h1-bash-guard.sh não está ligado a Bash' && echo sim)"
liga6 'p[1]["matcher"] = "Write"'
caso "H2 ligado só a Write: aviso cita Edit"             sim "$(h6 "$OK6" "$P6" | grep 'AUTOTESTE' | grep -q 'h2-write-guard.sh não está ligado a Edit' && echo sim)"
liga6 'p[0]["matcher"] = "*"; p[1]["matcher"] = "Edit|Write"'
caso "matcher * e Edit|Write cobrem: 0 bytes"            0 "$(h6 "$OK6" "$P6" | wc -c | tr -d ' ')"
mv "$P6/.claude/settings.json" "$P6/.claude/settings.local.json"
caso "só settings.local.json (não conta): avisa"         sim "$(h6 "$OK6" "$P6" | grep 'AUTOTESTE' | grep -q 'settings.json. ausente' && echo sim)"
echo '{"hooks": ' > "$P6/.claude/settings.json"
caso "settings.json inválido: avisa"                     sim "$(h6 "$OK6" "$P6" | grep 'AUTOTESTE' | grep -q 'settings.json. ausente, inválido' && echo sim)"
cp "$ST6" "$P6/.claude/settings.json"; rm -f "$P6/.claude/settings.local.json"
caso "autoteste não cria faber-autoteste.txt nem TASK-0" nada "$(ls -d "$P6/faber-autoteste.txt" "$P6/faber/tasks/TASK-0" "$SB/faber-autoteste.txt" "$SB/faber/tasks/TASK-0" 2>/dev/null || echo nada)"
rm -rf "$D6"
echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
