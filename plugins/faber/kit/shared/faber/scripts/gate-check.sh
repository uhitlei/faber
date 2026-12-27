#!/bin/bash
# =============================================================================
# gate-check.sh — validador determinístico de transições de estado (zero LLM)
# ARQUITETURA §6.2 (nenhuma transição sem validar os artefatos do destino),
# §15 (rejeita autoaprovação; anti-loop; regressão só com motivo),
# §17 (handoff sem evidência = inválido), §18 (critérios objetivos por gate).
#
# Regras implementadas:
#   · entrar em 'done' é proibido: o done é derivado do merge (§6.3) e
#     G8/G9 vão para a issue pelo close-task.sh, depois do merge;
#   · sair de 'done' é proibido, inclusive do done DERIVADO (effective-state.sh:
#     cópia do trunk em pr-open = PR mergeada);
#   · entrar em pr-open exige a consolidação documental: handoff do doc-writer
#     com toda evidência local gravada depois da última entrada em ready-for-pr
#     (ou em developed, se mais recente), ou
#     doc_sync: {status: not-applicable, reason} (transition.sh --doc-sync-na);
#     o campo `pr` é opcional (a PR nasce depois, no open-pr.sh);
#   · evidência iniciando com http(s):// é URL (CI/Sonar) — não é checada como
#     arquivo local;
#   · "último handoff" ordenado pelo prefixo NUMÉRICO (10 > 2);
#   · aprovador validado POR GATE (§18): G1/G6/G8 = _schema.owner (o G1 também
#     aceita contract, com contract_hash e delivery gravados pelo gate-set.sh, §24) ·
#     G3 = gate-check · G2/G4/G5/G7/G9 = cto;
#   · placeholder '{{' restante em spec.md bloqueia a entrada em ready-for-dev;
#   · `ui_impact` (true|false) obrigatório para ENTRAR em ready-for-dev — só na
#     PRIMEIRA entrada;
#   · `ui_impact: true` + FABER_E2E=on exige, em validation → my-review,
#     evidência de E2E REALMENTE executado (5 condições no MESMO log do
#     evidence.sh — ver qualifica_e2e);
#   · G3 (destino developed): para lint, build e test vale o log MAIS RECENTE
#     (maior NN) de slug igual ao rótulo ou 'rótulo-*' (test-run, build-validation)
#     que não seja repro/before/antes; tem de ter o cabeçalho do
#     evidence.sh e exit code 0;
#   · chave de topo que não existe no template (ex.: nome em português) bloqueia.
#   · G1 exigido em in-development e em todo destino de developed a pr-open;
#   · lane/lane_size (via rápida) são do lane.sh, chamado pelo transition.sh.
#   · developed e ready-for-pr rodam diff-scan.sh e conferem se lint/build/test
#     são da árvore atual (# tree:); in-development conta as voltas da revisão.
#     São AVISO[slug] até o slug entrar em FABER_GUARDS_BLOCK (faber.env).
#
# Uso: gate-check.sh <TASK-XXX | path-da-pasta> <estado-destino> [--reason "..."]
# Saída: lista TODAS as pendências (não só a primeira).
# Exit:  0 = transição liberada · 1 = bloqueada ou uso incorreto.
# =============================================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$SCRIPT_DIR/lib/config.sh"
TEMPLATE="$SCRIPT_DIR/../templates/state.template.yaml"
TASKS_DIR="$SCRIPT_DIR/../tasks"

uso() { echo "uso: gate-check.sh <TASK-XXX | path> <estado-destino> [--reason \"...\"]"; exit 1; }

[ $# -ge 2 ] || uso
ALVO="$1"; DESTINO="$2"; shift 2
REASON=""
while [ $# -gt 0 ]; do
  case "$1" in
    --reason)
      REASON="${2:-}"
      shift
      [ $# -gt 0 ] && shift   # --reason sem valor não trava o parser
      ;;
    *) uso ;;
  esac
done

if [ -d "$ALVO" ]; then DEMANDA_DIR="$ALVO"
elif [ -d "$TASKS_DIR/$ALVO" ]; then DEMANDA_DIR="$TASKS_DIR/$ALVO"
else echo "BLOQUEIO: pasta da demanda não encontrada ($ALVO)"; exit 1; fi

STATE="$DEMANDA_DIR/state.yaml"
[ -f "$STATE" ] || { echo "BLOQUEIO: $STATE não existe"; exit 1; }

if ! python3 -c "import yaml" >/dev/null 2>&1 && ! command -v ruby >/dev/null 2>&1; then
  echo "BLOQUEIO: nem python3+PyYAML nem ruby disponíveis para ler YAML (pip3 install pyyaml)"
  exit 1
fi

yaml_to_json() {
  if python3 -c "import yaml" >/dev/null 2>&1; then
    python3 -c "import json,sys,yaml; print(json.dumps(yaml.safe_load(open(sys.argv[1]))))" "$1"
  else
    ruby -ryaml -rjson -e 'puts YAML.load_file(ARGV[0]).to_json' "$1"
  fi
}

TMP_INST=$(mktemp); TMP_SCHEMA=$(mktemp)
trap 'rm -f "$TMP_INST" "$TMP_SCHEMA"' EXIT
yaml_to_json "$STATE" > "$TMP_INST" 2>/dev/null \
  || { echo "BLOQUEIO: state.yaml inválido (não parseia como YAML)"; exit 1; }
yaml_to_json "$TEMPLATE" > "$TMP_SCHEMA" 2>/dev/null \
  || { echo "BLOQUEIO: template do schema não parseia ($TEMPLATE)"; exit 1; }

# Verificação de push (só quando destino = code-review): branch no remoto?
PUSH="nao-verificado"
if [ "$DESTINO" = "code-review" ]; then
  BRANCH=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1])).get('branch') or '')" "$TMP_INST")
  if [ -n "$BRANCH" ]; then
    if git -C "$SCRIPT_DIR" ls-remote --exit-code --heads "$FABER_REMOTE" "$BRANCH" >/dev/null 2>&1; then
      PUSH="sim"
    else
      PUSH="nao"   # inclui falha de rede: explícito, jamais inferido (§4 do CLAUDE.md)
    fi
  fi
fi

export FABER_E2E FABER_E2E_CMD_REGEX FABER_E2E_SUMMARY_REGEX FABER_E2E_FAIL_REGEX FABER_CMD_E2E FABER_OWNER
export FABER_CMD_LINT FABER_CMD_BUILD FABER_CMD_TEST FABER_GUARDS_BLOCK
# árvore do código no disco (lib/config.sh): a evidência tem de ser desta versão
TREE_NOW=""
case "$DESTINO" in (developed|ready-for-pr) TREE_NOW=$(faber_tree "$DEMANDA_DIR" 2>/dev/null) ;; esac
export TREE_NOW
# done derivado (§6.3): PR já mergeada também "não sai de done". Sem fetch:
# ref do trunk atrasada não deriva e a transição passa.
DERIVED=$("$SCRIPT_DIR/effective-state.sh" "$DEMANDA_DIR" 2>/dev/null | sed -n 's/^DERIVED=//p')
export DERIVED
python3 - "$TMP_INST" "$TMP_SCHEMA" "$DEMANDA_DIR" "$DESTINO" "$REASON" "$PUSH" "$SCRIPT_DIR" <<'PYEOF'
import glob, itertools, json, os, re, subprocess, sys
from datetime import datetime

inst = json.load(open(sys.argv[1]))
template = json.load(open(sys.argv[2]))
schema = template["_schema"]
ddir, destino, motivo, push = sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6]
OWNER = schema.get("owner") or os.environ.get("FABER_OWNER") or "owner"

bloqueios = []
def b(msg): bloqueios.append(msg)

# Verificação nova nasce aviso; bloqueia só com o slug em FABER_GUARDS_BLOCK.
BLOQ = {x.strip() for x in (os.environ.get("FABER_GUARDS_BLOCK") or "").split(",") if x.strip()}
avisos = []
def alerta(slug, msg):
    if slug in BLOQ:
        b(f"[{slug}] {msg}")
    else:
        avisos.append(f"AVISO[{slug}]: {msg}")

estados = schema["states"]
atual = inst.get("state")

# §18, tabela de gates: quem pode aprovar cada gate.
APROVADOR_POR_GATE = {
    "G1": {OWNER, "contract"}, "G6": {OWNER}, "G8": {OWNER},
    "G3": {"gate-check"},
    "G2": {"cto"}, "G4": {"cto"}, "G5": {"cto"}, "G7": {"cto"}, "G9": {"cto"},
}

# ── validações genéricas da instância ──────────────────────────────────────
if destino not in estados:
    print(f"BLOQUEIO: estado-destino '{destino}' não existe no _schema (§6.2)")
    sys.exit(1)
if atual not in estados:
    b(f"state '{atual}' inválido no state.yaml")
# O contrato é o template: chave de topo fora dele (nome antigo em português,
# erro de digitação) seria ignorada em silêncio — ex.: 'impacto_ui: true' não
# ligaria a exigência de E2E.
estranhas = sorted(set(inst) - set(template))
if estranhas:
    b(f"chave(s) fora do contrato no state.yaml: {', '.join(estranhas)} — as chaves "
      "são as de faber/templates/state.template.yaml (task, title, type, state, "
      "ui_impact, blocking, ...)")
if "_schema" in inst:
    b("instância contém bloco _schema (vazamento do template — cópia deve ser scriptada)")
if inst.get("type") not in schema["types"]:
    b(f"type '{inst.get('type')}' fora do enum (§14)")

demanda, issue = inst.get("task") or "", inst.get("issue")
if not re.match(r"^TASK-\d+$", demanda):
    b(f"task '{demanda}' fora do padrão TASK-<issue#> (D5)")
elif issue != int(demanda.split("-")[1]):
    b(f"task '{demanda}' incoerente com issue {issue} (D5: ID = número da issue)")
if inst.get("branch") != f"feature/{demanda}":
    b(f"branch '{inst.get('branch')}' incoerente (esperado feature/{demanda})")

impacto_ui = inst.get("ui_impact")
if impacto_ui is not None and not isinstance(impacto_ui, bool):
    b(f"ui_impact '{impacto_ui}' inválido — use true ou false")

gates = inst.get("gates") or {}
if list(gates.keys()) != schema["gates"]:
    b("chaves de gates diferem de G1..G9")
for g, dados in gates.items():
    st = (dados or {}).get("status")
    if st not in schema["gate_status"]:
        b(f"{g}: status '{st}' fora do enum")
    if st == "approved":
        apr = dados.get("approver")
        permitidos = APROVADOR_POR_GATE.get(g, set(schema["approvers"]))
        por_contrato = g == "G1" and apr == "contract" and apr != OWNER
        if por_contrato and not (re.fullmatch(r"[0-9a-f]{64}", str(dados.get("contract_hash"))) and dados.get("delivery")):
            b("G1: aprovado por contrato sem contract_hash/delivery — só o gate-set.sh registra (§24)")
        if g in schema["human_gates"] and apr != OWNER and not por_contrato:
            b(f"{g}: gate humano com approver '{apr}' — AUTOAPROVAÇÃO rejeitada (§15; só {OWNER})")
        elif apr not in permitidos:
            b(f"{g}: approver '{apr}' não permitido para este gate (§18: {sorted(permitidos)})")
        if not dados.get("at"):
            b(f"{g}: approved sem timestamp 'at'")
        if g in ("G3", "G5") and not dados.get("evidence"):
            b(f"{g}: approved sem 'evidence' (§18 exige critério objetivo verificável)")

def gate_aprovado(g): return (gates.get(g) or {}).get("status") == "approved"

# ── anti-loop (§15): 3+ invocações do mesmo (agente, input) ────────────────
contagem = {}
for inv in inst.get("invocations") or []:
    chave = (inv.get("agent"), inv.get("input"))
    contagem[chave] = contagem.get(chave, 0) + 1
for (agente, entrada), n in contagem.items():
    if n >= 3:
        b(f"anti-loop violado: {n} entradas em 'invocations' com agent '{agente}' e o mesmo input '{entrada}' (máx. 2; §15)")

# ── handoff mais recente (§17): evidências obrigatórias e existentes ───────
def chave_handoff(p):
    m = re.match(r"(\d+)", os.path.basename(p))
    return (int(m.group(1)) if m else 10**9, os.path.basename(p))
handoffs = sorted(glob.glob(os.path.join(ddir, "handoffs", "*.md")), key=chave_handoff)

def evidencias(texto):
    """Itens da lista `evidence:` de um handoff (inline ou em bloco)."""
    m_inline = re.search(r"^evidence:\s*\[(.*?)\]", texto, re.M)
    m_bloco = re.search(r"^evidence:\s*\n((?:\s*-\s*.+\n?)+)", texto, re.M)
    if m_inline:
        return [i.strip().strip("'\"") for i in m_inline.group(1).split(",") if i.strip()]
    if m_bloco:
        return [mm.group(1).strip().strip("'\"")
                for mm in re.finditer(r"^\s*-\s*(.+)$", m_bloco.group(1), re.M)]
    return []

# Bloquear ou cancelar é a saída de emergência: não depende do handoff.
if handoffs and destino not in ("blocked", "cancelled"):
    ultimo = handoffs[-1]
    itens = evidencias(open(ultimo).read())
    if not itens:
        b(f"handoff '{os.path.basename(ultimo)}' sem itens no campo 'evidence' (handoff inválido, §17)")
    for ev in itens:
        if re.match(r"^https?://", ev):
            continue  # URL (CI, Sonar) — não é arquivo local
        p = os.path.join(ddir, ev)
        if not (os.path.isfile(p) and os.path.getsize(p) > 0):
            b(f"handoff '{os.path.basename(ultimo)}': evidence '{ev}' inexistente ou vazio (§17)")

# ── regras de origem ───────────────────────────────────────────────────────
if atual == "done":
    b("sair de 'done' é proibido — reabertura gera NOVA demanda vinculada (§6.2)")
elif os.environ.get("DERIVED") == "yes":
    b("a PR já foi mergeada (done derivado: a cópia do trunk está em pr-open) — sair de "
      "'done' é proibido; feche com faber/scripts/close-task.sh (da raiz). Reabertura gera "
      "NOVA demanda vinculada (§6.2)")
if atual == "blocked":
    origem = (inst.get("blocking") or {}).get("previous_state")
    if destino != origem:
        b(f"saída de 'blocked' deve retornar a blocking.previous_state '{origem}', não '{destino}' (§6.2)")

# ── regressão exige motivo (§6.2/§15) ──────────────────────────────────────
LINEARES = estados[:estados.index("done") + 1]
if atual in LINEARES and destino in LINEARES:
    if LINEARES.index(destino) < LINEARES.index(atual) and not motivo:
        b(f"regressão {atual} -> {destino} sem --reason (§6.2: só com motivo registrado)")

# ── artefatos por estado-destino (§6.2/§18) ────────────────────────────────
def arquivo_ok(nome):
    p = os.path.join(ddir, nome)
    return os.path.isfile(p) and os.path.getsize(p) > 0

def exige_arquivo(nome, contexto):
    if not arquivo_ok(nome):
        b(f"{contexto}: '{nome}' ausente ou vazio na pasta da demanda")

def exige_gate(g, contexto):
    if not gate_aprovado(g):
        b(f"{contexto}: {g} ({(gates.get(g) or {}).get('name')}) não está 'approved'")

# ── evidência de E2E REALMENTE executado ───────────────────────────────────
# Nome de arquivo não é prova; "citou o runner" também não. A prova exige as
# CINCO condições no MESMO arquivo gravado pelo evidence.sh:
#   (i)   '# comando:' casa FABER_E2E_CMD_REGEX (o subcomando que EXECUTA) e
#         NÃO contém --list/--dry-run;
#   (ii)  '# exit code:' = 0;
#   (iii) o CORPO tem o sumário de execução do runner (FABER_E2E_SUMMARY_REGEX);
#   (iv)  '# comando:' NÃO contém '|' (o pipe rouba o exit code);
#   (v)   o CORPO não tem sumário de falha (FABER_E2E_FAIL_REGEX).
def _rx(chave, default):
    try:
        return re.compile(os.environ.get(chave) or default, re.I)
    except re.error:
        return re.compile(default, re.I)
E2E_ON = (os.environ.get("FABER_E2E") or "off").lower() in ("on", "true", "1", "sim", "yes")
CMD_E2E = os.environ.get("FABER_CMD_E2E") or "<comando E2E>"
FIM_CABECALHO = re.compile(r"^#\s*[─-]{10,}\s*$")
RE_CMD_EXEC = _rx("FABER_E2E_CMD_REGEX", r"playwright\S*\s+test\b")
RE_CMD_SEM_EXECUCAO = re.compile(r"--list\b|--dry-run\b", re.I)
RE_CMD_PIPE = re.compile(r"\|")
RE_SUMARIO = _rx("FABER_E2E_SUMMARY_REGEX", r"\d+\s+passed\b")
RE_FALHA = _rx("FABER_E2E_FAIL_REGEX", r"\d+\s+failed\b")

def qualifica_e2e(comando, exit_code, tem_sumario, tem_falha):
    return bool(RE_CMD_EXEC.search(comando) and not RE_CMD_SEM_EXECUCAO.search(comando)
                and not RE_CMD_PIPE.search(comando) and exit_code == "0"
                and tem_sumario and not tem_falha)

def analisa_evidencia(path, max_cabecalho=400, max_corpo=60000):
    """(comando, exit_code, tem_sumario, tem_falha, tree) de um log do evidence.sh."""
    comando = exit_code = tree = None
    tem_sumario = tem_falha = False
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            no_cabecalho = True
            for i, linha in enumerate(fh):
                if i == 0:
                    if "evidence.sh" not in linha:
                        return None, None, False, False, None
                    continue
                if no_cabecalho:
                    if i > max_cabecalho or FIM_CABECALHO.match(linha):
                        no_cabecalho = False
                        continue
                    m = re.match(r"^#\s*comando:\s*(.*)$", linha)
                    if m and comando is None:
                        comando = m.group(1)
                    m = re.match(r"^#\s*exit code:\s*(\S+)", linha)
                    if m and exit_code is None:
                        exit_code = m.group(1)
                    m = re.match(r"^#\s*tree:\s*(\S+)", linha)
                    if m and tree is None:
                        tree = m.group(1)
                else:
                    if RE_SUMARIO.search(linha):
                        tem_sumario = True
                    if RE_FALHA.search(linha):
                        tem_falha = True
                    if (tem_sumario and tem_falha) or i > max_corpo:
                        break
    except OSError:
        return None, None, False, False, None
    return comando, exit_code, tem_sumario, tem_falha, tree

def evidence_e2e(ddir):
    achados = []
    for p in sorted(glob.glob(os.path.join(ddir, "evidence", "*"))):
        if not (os.path.isfile(p) and os.path.getsize(p) > 0):
            continue
        comando, exit_code, tem_sumario, tem_falha, _ = analisa_evidencia(p)
        if comando and qualifica_e2e(comando, exit_code, tem_sumario, tem_falha):
            achados.append(os.path.basename(p))
    return achados

def recentes():
    """{rótulo: log mais recente (maior NN)} de lint/build/test. Vale o slug igual ao
    rótulo ou começando por 'rótulo-' (NN-test-run.log, NN-build-validation.log);
    rebuild-docs, latest-smoke e e2e-test não. repro/before/antes são a reprodução
    do bug (vermelha de propósito) e não contam."""
    logs = [p for p in glob.glob(os.path.join(ddir, "evidence", "*.log"))
            if os.path.isfile(p) and not re.search(r"repro|before|antes", os.path.basename(p))]
    slug = lambda p: re.sub(r"^\d+-|\.log$", "", os.path.basename(p))
    return {r: (sorted((p for p in logs if (slug(p) + "-").startswith(r + "-")), key=chave_handoff) or [None])[-1]
            for r in ("lint", "build", "test")}

def gerar(rotulo):
    return (f"gere com: faber/scripts/evidence.sh {demanda or 'TASK-XXX'} {rotulo} -- "
            + (os.environ.get("FABER_CMD_" + rotulo.upper()) or f"<comando de {rotulo}>"))

TREE_NOW = os.environ.get("TREE_NOW") or ""
def confere_arvore(path, rotulo, tree):
    """stale-evidence: o log tem de ser da árvore do código de agora."""
    nome = os.path.basename(path)
    if not TREE_NOW:
        return alerta("stale-evidence", f"não deu para ler a árvore do código e conferir evidence/{nome}")
    if tree == TREE_NOW:
        return
    mudou = "sem '# tree:' no cabeçalho"
    if tree:
        r = subprocess.run(["git", "-C", ddir, "diff", "--name-only", tree, TREE_NOW],
                           capture_output=True, text=True)
        nomes = r.stdout.split() if r.returncode == 0 else []
        mudou = "mudou: " + (", ".join(nomes[:5]) + (" ..." if len(nomes) > 5 else "") if nomes else "?")
    alerta("stale-evidence", f"evidence/{nome} é de outra versão do código; {mudou} — {gerar(rotulo)}")

# diff-scan.sh: uma linha por achado, '<slug> <arquivo>:<linha> <detalhe>'.
DIFF_SLUGS = {"secret", "test-skip", "test-removed", "lint-suppress", "debug-log",
              "swallowed-error", "lint-config", "protected-path", "guardrail-file", "diff-scan"}
def diff_scan():
    try:
        r = subprocess.run([os.path.join(sys.argv[7], "diff-scan.sh"), ddir],
                           capture_output=True, text=True)
        rc, saida = r.returncode, r.stdout
        erro = (r.stdout + r.stderr).strip()
    except OSError as exc:
        rc, saida, erro = 2, "", str(exc)
    if rc != 0:  # não mediu: falha fechada se algum slug do diff já bloqueia
        msg = f"diff-scan.sh não rodou (exit {rc}): {' '.join(erro.split())[:300]}"
        if BLOQ & DIFF_SLUGS:
            b(f"[diff-scan] {msg}")
        else:
            alerta("diff-scan", msg)
        return
    for linha in saida.splitlines():
        slug, _, resto = linha.strip().partition(" ")
        if slug:
            alerta(slug, resto)

# Nenhum salto passa do G1 (§18): de developed a pr-open, em todas as vias.
if destino in ("developed", "code-review", "validation", "my-review", "ready-for-pr", "pr-open"):
    exige_gate("G1", destino)

if destino == "refinement":
    exige_arquivo("spec.md", "refinement")
elif destino == "ready-for-dev":
    exige_arquivo("spec.md", "ready-for-dev")
    exige_arquivo("refinement.md", "ready-for-dev")
    spec_path = os.path.join(ddir, "spec.md")
    if os.path.isfile(spec_path):
        n_ph = open(spec_path).read().count("{{")
        if n_ph:
            b(f"ready-for-dev: spec.md contém {n_ph} placeholder(s) '{{{{' não preenchido(s) (Skill spec-task regra 3; DoR/G1)")
    # ui_impact obrigatório só na PRIMEIRA entrada em ready-for-dev
    ja_passou_rfd = any((h or {}).get("to_state") == "ready-for-dev"
                        for h in (inst.get("history") or []))
    estado_posterior = (atual in LINEARES
                        and LINEARES.index(atual) > LINEARES.index("ready-for-dev"))
    if not (ja_passou_rfd or estado_posterior) and not isinstance(impacto_ui, bool):
        b("ready-for-dev: campo 'ui_impact' (true|false) ausente ou não preenchido "
          "no state.yaml — declare no refinamento se a demanda muda a interface do "
          "produto. É ele que liga a exigência de E2E no G5.")
elif destino == "in-development":
    exige_gate("G1", "in-development")
    # Teto de voltas da revisão: conta as voltas depois da última aprovação do G1
    # pelo Owner (gates.G1.at); entrar e sair de blocked não zera. Volta sem data
    # legível conta.
    REVISAO = ("code-review", "validation", "my-review")
    def quando(s):
        try:
            t = datetime.fromisoformat(str(s).replace("Z", "+00:00"))
            return t if t.tzinfo else t.astimezone()
        except ValueError:
            return None
    g1 = quando((gates.get("G1") or {}).get("at")) if gate_aprovado("G1") else None
    voltas = sum(1 for h in (inst.get("history") or []) if (h or {}).get("to_state") == "in-development"
                 and h.get("from_state") in REVISAO and not (g1 and quando(h.get("at")) and quando(h.get("at")) <= g1))
    if atual in REVISAO and voltas >= 2:
        alerta("review-rounds", "3ª volta da revisão sem aprovar: mova para blocked (--reason) "
               "e chame o Owner; a conta só recomeça quando o Owner aprovar o G1 de novo")
elif destino == "developed":
    # §18-G3: de cada um vale o log MAIS RECENTE (maior NN).
    for rotulo, path in recentes().items():
        if not path:
            b(f"developed: nenhum log de {rotulo} em evidence/ (§18-G3) — {gerar(rotulo)}")
            continue
        nome = os.path.basename(path)
        comando, exit_code, _, _, tree = analisa_evidencia(path)
        if comando is None or exit_code is None:
            b(f"developed: evidence/{nome} (o {rotulo} mais recente) não tem o cabeçalho "
              f"do evidence.sh — log feito à mão não vale (§18-G3) — {gerar(rotulo)}")
        elif exit_code != "0":
            b(f"developed: evidence/{nome} (o {rotulo} mais recente) terminou com "
              f"'# exit code: {exit_code}' — corrija e {gerar(rotulo)}")
        else:
            confere_arvore(path, rotulo, tree)
    diff_scan()
elif destino == "code-review":
    exige_gate("G3", "code-review")
    if push != "sim":
        b(f"code-review: branch '{inst.get('branch')}' não encontrada no remoto (push não verificado; §6.2)")
elif destino == "validation":
    exige_arquivo("review.md", "validation")
    exige_gate("G4", "validation")
elif destino == "my-review":
    exige_gate("G5", "my-review")
    if impacto_ui is True and E2E_ON and not evidence_e2e(ddir):
        b("my-review: ui_impact=true exige evidência de E2E EXECUTADO e nenhum "
          "log de evidence/ qualifica. Como resolver: faber/scripts/evidence.sh "
          f"{demanda or 'TASK-XXX'} e2e -- {CMD_E2E} — chame o runner DIRETO, SEM PIPE, "
          "com a suíte VERDE. Um log do evidence.sh só conta com as 5 condições juntas: "
          "(i) '# comando:' casa FABER_E2E_CMD_REGEX, sem --list/--dry-run; (ii) "
          "'# exit code:     0'; (iii) sumário de execução no corpo; (iv) sem '|' no "
          "comando; (v) sem sumário de falha no corpo. Nome de arquivo com 'e2e' ou "
          "wrapper 'bash script.sh' NÃO são prova de execução.")
elif destino == "ready-for-pr":
    exige_gate("G6", "ready-for-pr")
    for rotulo, path in recentes().items():
        if path:
            confere_arvore(path, rotulo, analisa_evidencia(path)[4])
    diff_scan()
elif destino == "pr-open":
    exige_gate("G7", "pr-open")
    # `pr` é opcional: o open-pr.sh registra pr-open, publica e só então cria a PR.
    # Consolidação documental NA PR (§6.3): vale um handoff `from_agent: doc-writer`
    # com TODA evidência local gravada (# início: do evidence.sh) depois da última entrada
    # em ready-for-pr ou developed (uma volta ao código vale mesmo sem novo ready-for-pr); ou doc_sync not-applicable com motivo (decisão do CTO).
    def instante(s):  # aceita -0300 (evidence.sh) e -03:00 (history)
        try:
            return datetime.strptime(str(s).strip().replace("Z", "+00:00"), "%Y-%m-%dT%H:%M:%S%z")
        except ValueError:
            return None
    corte = max((t for t in (instante((h or {}).get("at")) for h in inst.get("history") or []
                             if (h or {}).get("to_state") in ("developed", "ready-for-pr")) if t), default=None)
    def gravada_depois(p):
        if corte is None:
            return True
        with open(p, encoding="utf-8", errors="replace") as fh:
            m = re.search(r"^#\s*início:\s*(\S+)", "".join(itertools.islice(fh, 12)), re.M)
        t = instante(m.group(1)) if m else None
        return bool(t and t >= corte)
    problemas, consolidado = [], False
    for h in handoffs:
        texto_h = open(h).read()
        if not re.search(r"^from_agent:\s*['\"]?doc-writer['\"]?\s*$", texto_h, re.M):
            continue
        locais = [os.path.join(ddir, i) for i in evidencias(texto_h) if not re.match(r"^https?://", i)]
        if not locais or not all(os.path.isfile(p) and os.path.getsize(p) > 0 for p in locais):
            problemas.append(f"{os.path.basename(h)} sem evidência local existente")
        elif not all(gravada_depois(p) for p in locais):
            problemas.append(f"{os.path.basename(h)} tem evidência anterior à última entrada em ready-for-pr/developed "
                             f"({corte.isoformat()}) — rode o doc-writer de novo")
        else:
            consolidado = True
    ds = inst.get("doc_sync") if isinstance(inst.get("doc_sync"), dict) else {}
    if not consolidado and ds.get("status") == "not-applicable":
        if not str(ds.get("reason") or "").strip():
            b("pr-open: doc_sync not-applicable sem motivo. Como resolver: "
              f"faber/scripts/open-pr.sh {demanda or 'TASK-XXX'} --title \"...\" --no-docs "
              "\"<por que as specs não mudam>\" (decisão do CTO)")
    elif not consolidado:
        b("pr-open: falta a consolidação documental na PR"
          + (f" ({'; '.join(problemas)})" if problemas else "")
          + ". Como resolver: depois de integrar o trunk, invoque o doc-writer (Skill "
          "spec-sync) na feature branch — o handoff `from_agent: doc-writer` com evidência do "
          "evidence.sh libera; se a demanda não muda as specs, faber/scripts/open-pr.sh "
          f"{demanda or 'TASK-XXX'} --title \"...\" --no-docs \"<motivo>\" (decisão do CTO)")
elif destino == "done":
    # transicionar commitaria na branch depois da PR; o merge é o que leva a done
    b(f"done é derivado do merge (§6.3), não se transiciona para ele. Como resolver: "
      f"depois do merge da PR (G8), rode faber/scripts/close-task.sh {demanda or 'TASK-XXX'}, da raiz")
elif destino == "blocked":
    blq = inst.get("blocking") or {}
    if not blq.get("reason"):
        b("blocked: blocking.reason obrigatório (§6.2)")
    if blq.get("previous_state") not in estados:
        b(f"blocked: blocking.previous_state '{blq.get('previous_state')}' inválido")
elif destino == "cancelled":
    if not motivo:
        b(f"cancelled: exige --reason (decisão explícita de {OWNER} registrada; §6.2)")

# ── resultado ──────────────────────────────────────────────────────────────
# Discovery é opt-in nas demandas históricas, mas pacote presente sempre ativa.
if destino in ("ready-for-dev", "in-development", "developed", "code-review",
               "validation", "my-review", "ready-for-pr", "pr-open", "done"):
    cfg = inst.get("discovery")
    pacote = os.path.exists(os.path.join(ddir, "requirements"))
    if cfg is not None and (not isinstance(cfg, dict) or type(cfg.get("required")) is not bool):
        b("discovery.required deve ser booleano")
    if pacote or (isinstance(cfg, dict) and cfg.get("required") is True) or (gates.get("G1") or {}).get("requirements_hash"):
        try:
            sys.path.insert(0, os.path.join(sys.argv[7], "lib"))
            from requirements import delivery_hash
            fingerprint = delivery_hash(ddir)
            if destino != "ready-for-dev" and (gates.get("G1") or {}).get("requirements_hash") != fingerprint:
                b("G1 não corresponde à revisão atual dos requisitos; renovar aprovação humana")
        except Exception as exc:
            b(f"discovery: {exc}")

print(f"gate-check: {demanda or '?'}: {atual} -> {destino}")
for x in sorted(BLOQ - DIFF_SLUGS - {"stale-evidence", "review-rounds", "no-verify"}):  # o Owner acha que promoveu
    avisos.append(f"AVISO[guards-block]: slug desconhecido {x!r} em FABER_GUARDS_BLOCK (lista separada por vírgula)")
for msg in avisos:
    print(msg)
if bloqueios:
    for msg in bloqueios:
        print(f"BLOQUEIO: {msg}")
    print(f"RESULTADO: BLOQUEADA ({len(bloqueios)} pendência(s))")
    sys.exit(1)
print("RESULTADO: TRANSIÇÃO LIBERADA")
PYEOF
