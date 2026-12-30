#!/bin/bash
# H5 — SubagentStop: confere o handoff mais recente (formato §17) e registra a
# invocação — no log.md E em `invocations` do state.yaml (base do anti-loop —
# §13-H5/§15; o gate-check conta por (agent, input) no state.yaml).
# `input` é a assinatura das entradas: para cada item de inputs_consumed que é
# arquivo (relativo à pasta da demanda ou à raiz do repo), caminho@<8 hex do
# sha256 do conteúdo>; o resto entra como texto. Mesmas entradas com o mesmo
# conteúdo = mesma assinatura (conta para o limite); conteúdo novo, não conta.
# Demanda certa: em branch feature/TASK-N, só os handoffs da TASK-N valem. A
# data do arquivo e a transcrição não bastam: integrar o trunk (ou criar o
# worktree) regrava os handoffs das demandas já mergeadas com data de agora, e o
# subagente cita as pastas delas ao resolver conflito. Fora de branch de demanda,
# valem as que a transcrição (agent_transcript_path) cita; sem isso, o mais
# recente de qualquer demanda. A invocação também grava `model` (o último
# "model":"claude-…" da transcrição, se houver) e `lane` do state (fast|full).
# Handoff já registrado não grava nada: a linha repetida no log.md sujava a
# árvore depois de pr-open, quando nada mais pode ser commitado.
# Handoff INVÁLIDO = bloqueia o encerramento UMA vez (stop_hook_active evita
# loop). Handoff AUSENTE = aviso apenas (o hook não sabe se o subagente que
# parou era da fábrica — o CTO julga).
TMP=$(mktemp) || exit 0
trap 'rm -f "$TMP"' EXIT
cat > "$TMP"
python3 - "$TMP" <<'PYEOF'
import glob, hashlib, json, os, re, subprocess, sys, time
from datetime import datetime

try:
    data = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(0)
if data.get("stop_hook_active"):
    sys.exit(0)          # já bloqueamos uma vez — não entrar em loop
cwd = data.get("cwd") or os.getcwd()
base = os.path.join(cwd, "faber", "tasks")
if not os.path.isdir(base):
    sys.exit(0)

JANELA = 15 * 60         # handoff "desta invocação" = modificado há < 15 min
agora = time.time()
try:
    with open(data.get("agent_transcript_path") or "", errors="replace") as f:
        transcrito = f.read()
except Exception:
    transcrito = ""      # sem transcrição: não dá para saber a demanda nem o modelo
try:
    branch = subprocess.run(["git", "-C", cwd, "branch", "--show-current"],
                            capture_output=True, text=True, timeout=5).stdout.strip()
except Exception:
    branch = ""
da_branch = re.fullmatch(r"feature/(TASK-\d+)", branch)
suas = ({da_branch.group(1)} if da_branch
        else set(re.findall(r"faber/tasks/(TASK-\d+)/", transcrito)))
modelos = re.findall(r'"model"\s*:\s*"(claude-[^"]+)"', transcrito)
recentes = [p for p in glob.glob(os.path.join(base, "TASK-*", "handoffs", "*.md"))
            if agora - os.path.getmtime(p) < JANELA
            and (not suas or p.split(os.sep)[-3] in suas)]
if not recentes:
    print(json.dumps({"systemMessage":
        "H5: subagente encerrou sem handoff novo em faber/tasks/*/handoffs/ "
        "(últimos 15 min). Se era um subagente da fábrica, o handoff é obrigatório (§17)."}))
    sys.exit(0)

ultimo = max(recentes, key=os.path.getmtime)
pasta_demanda = os.path.dirname(os.path.dirname(ultimo))
texto = open(ultimo).read()
m = re.search(r"```yaml\n(.*?)```", texto, re.S)
bruto = m.group(1) if m else texto
problemas = []
d = {}
try:
    import yaml
    d = yaml.safe_load(bruto) or {}
    for campo in ("task", "from_agent", "to_agent", "suggested_state", "inputs_consumed", "evidence"):
        if not d.get(campo):
            problemas.append(f"campo '{campo}' ausente/vazio")
    for ev in (d.get("evidence") or []):
        if isinstance(ev, str) and not ev.startswith("http"):
            p = os.path.join(pasta_demanda, ev)
            if not (os.path.isfile(p) and os.path.getsize(p) > 0):
                problemas.append(f"evidência '{ev}' inexistente/vazia")
except Exception as e:
    problemas.append(f"não parseia como YAML ({e.__class__.__name__})")

if problemas:
    print(json.dumps({"decision": "block",
                      "reason": f"H5: handoff '{os.path.relpath(ultimo, cwd)}' inválido: "
                                + "; ".join(problemas) +
                                ". Corrija o handoff antes de encerrar. Modelo: faber/templates/handoff.template.md (§17)."}))
    sys.exit(0)

def assinatura(itens):
    partes = []
    for item in (itens if isinstance(itens, list) else [itens]):
        item = str(item).strip()
        try:
            arq = next(p for p in (os.path.join(pasta_demanda, item), os.path.join(cwd, item))
                       if os.path.isfile(p))
            with open(arq, "rb") as f:
                item += "@" + hashlib.sha256(f.read()).hexdigest()[:8]
        except (StopIteration, OSError):
            pass             # não é arquivo (ou não dá para ler): entra como texto
        partes.append(item)
    return ", ".join(partes)

# válido: registra a invocação — state.yaml (contador do anti-loop) + log.md
agora_iso = datetime.now().astimezone().isoformat(timespec="seconds")
registrado = "log"
try:
    import yaml
    state_path = os.path.join(pasta_demanda, "state.yaml")
    if os.path.isfile(state_path):
        st = yaml.safe_load(open(state_path)) or {}
        invs = st.get("invocations") or []
        nome_handoff = os.path.basename(ultimo)
        if any(i.get("handoff") == nome_handoff for i in invs if isinstance(i, dict)):
            sys.exit(0)      # já registrado: nada novo aconteceu, nada a gravar
        inv = {"agent": d.get("from_agent"), "at": agora_iso,
               "input": assinatura(d.get("inputs_consumed") or []) or nome_handoff,
               "handoff": nome_handoff}
        if modelos:
            inv["model"] = modelos[-1]   # o último que respondeu (auditoria Sonnet/Opus)
        inv["lane"] = "fast" if st.get("lane") == "fast" else "full"
        invs.append(inv)
        st["invocations"] = invs
        # grava inteiro ou nada: falha no meio não trunca o state.yaml
        with open(state_path + ".tmp", "w", encoding="utf-8") as f:
            yaml.safe_dump(st, f, allow_unicode=True, sort_keys=False)
        os.replace(state_path + ".tmp", state_path)
        registrado = "state.yaml + log"
except Exception:
    pass
try:
    with open(os.path.join(pasta_demanda, "log.md"), "a") as f:
        f.write(f"- {agora_iso} H5: handoff {os.path.basename(ultimo)} validado "
                f"(from_agent={d.get('from_agent')}, suggested_state={d.get('suggested_state')}; "
                f"invocação: {registrado})\n")
except Exception:
    pass
sys.exit(0)
PYEOF