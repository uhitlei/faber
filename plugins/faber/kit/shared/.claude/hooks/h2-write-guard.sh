#!/bin/bash
# H2 — guarda-vidas de escrita (PreToolUse Write/Edit). ARQUITETURA §13-H2.
# Deny: arquivos de secrets (FABER_SECRET_FILES — nunca editados pelo
#       agente) · paths protegidos/gerados (FABER_PROTECTED_PATHS) ·
#       migrations com timestamp já existente no histórico (imutabilidade;
#       FABER_MIGRATIONS_DIR).
# Workflows (.github/workflows/*): ALLOW se a demanda ativa (branch
#       feature/TASK-XXX) tem workflow_unlock autorizado pelo Owner no
#       state.yaml; senão ASK (confirmação manual por execução). Autorização
#       só via faber/scripts/workflow-unlock.sh.
# Deny: faber/tasks/**/state.yaml (também em .claude/worktrees/*) quando a
#       edição muda qualquer chave de topo fora de ui_impact, discovery, pr e
#       related_to, deixa o YAML inválido ou cria o arquivo. Gates, estado,
#       histórico e invocações só mudam pelos scripts. Vale em qualquer modo.
# Aviso: config de lint existente (.eslintrc*, eslint.config.*, biome, ruff...) e
#       hook do git existente (.husky/*, .pre-commit-config.yaml, lefthook*.yml);
#       ask com lint-config em FABER_GUARDS_BLOCK (em bypass, deny).
# Ask:  .claude/settings.json, .claude/hooks/* e faber/config/faber.env —
#       os guarda-vidas da própria fábrica; edição só com confirmação do Owner.
# Deny: arquivo que já existe em evidence/ (evidência só cresce; criar é livre) e o
#       registro de ativação do modo autônomo (.git/faber-autonomy.json). Com o modo
#       ligado, também o contrato (faber/autonomy/contract.yaml) e ~/.ssh/ (§24).
# Modo bypass (sessão em bypassPermissions + FABER_BYPASS=on): nenhum ask —
#       ninguém está na tela para confirmar. Workflow sem workflow_unlock e
#       guarda-vidas da fábrica viram DENY (o agente registra a pendência para
#       o Owner e segue); o resto das regras não muda.
# Nota: a checagem de migrations depende de <remote>/<trunk> e <remote>/<main>
#       atualizados — gate-check.sh e /faber-pr executam `git fetch` antes. Sem
#       remoto, usa fallback conservador pelo index local.
TMP=$(mktemp) || exit 0
trap 'rm -f "$TMP"' EXIT
cat > "$TMP"
python3 - "$TMP" "$(cd "$(dirname "$0")" && pwd)" <<'PYEOF'
import json, os, re, subprocess, sys

sys.path.insert(0, sys.argv[2])
try:
    import faber_config as fc
except Exception:
    fc = None

try:
    with open(sys.argv[1]) as f:
        data = json.load(f)
except Exception:
    sys.exit(0)

if data.get("tool_name") not in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
    sys.exit(0)

ti = data.get("tool_input") or {}
path = ti.get("file_path") or ti.get("notebook_path") or ""
if not path:
    sys.exit(0)

cwd = data.get("cwd") or os.getcwd()
cfg = fc.carregar(cwd) if fc else {}
BYPASS = fc.em_bypass(data, cfg) if fc else False
OWNER = cfg.get("FABER_OWNER", "owner")
OWNER_NOME = cfg.get("FABER_OWNER_NAME", "Owner")
TRUNK = cfg.get("FABER_TRUNK", "develop")
MAIN = cfg.get("FABER_MAIN", "main")
REMOTE = cfg.get("FABER_REMOTE", "origin")
if not os.path.isabs(path):
    path = os.path.join(cwd, path)
path = os.path.realpath(path)   # realpath: /var -> /private/var no macOS


def decide(decision, reason):
    if decision == "deny":
        reason += " Não contorne por outro caminho: registre como pendência e siga."
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }
    }))
    sys.exit(0)


def deny(reason): decide("deny", reason)
def ask(reason): decide("ask", reason)
def allow(reason): decide("allow", reason)


def git_root():
    try:
        r = subprocess.run(["git", "rev-parse", "--show-toplevel"],
                           cwd=cwd, capture_output=True, text=True, timeout=5)
        return r.stdout.strip() if r.returncode == 0 else None
    except Exception:
        return None


def workflow_unlock_autorizado(root):
    if not root:
        return False
    try:
        r = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"],
                           cwd=cwd, capture_output=True, text=True, timeout=5)
        branch = r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return False
    mb = re.match(r"feature/(TASK-\d+)$", branch)
    if not mb:
        return False
    sp = os.path.join(root, "faber", "tasks", mb.group(1), "state.yaml")
    if not os.path.isfile(sp):
        return False
    try:
        import yaml
        with open(sp) as fh:
            st = yaml.safe_load(fh) or {}
    except Exception:
        return False
    wu = st.get("workflow_unlock") or {}
    return wu.get("authorized") is True and wu.get("by") == OWNER


root = git_root()
rel = os.path.relpath(path, root) if root else path
base = os.path.basename(path)

# 1. Arquivos de secrets — sempre por NOME, nunca editados pelo agente
secrets = fc.lista(cfg, "FABER_SECRET_FILES") if fc else [".env", ".env.local"]
if base in secrets:
    deny(f"H2: editar '{base}' é proibido — secrets entram por variável de ambiente, "
         "referidos por nome (§13-H2/§19).")

# 2. Paths protegidos/gerados do projeto (FABER_PROTECTED_PATHS)
for p in (fc.lista(cfg, "FABER_PROTECTED_PATHS") if fc else []):
    p = p.strip()
    if not p:
        continue
    if p.endswith("/"):
        if rel.startswith(p) or ("/" + p) in path:
            deny(f"H2: '{rel}' está sob o path protegido '{p}' — nunca editar (§13-H2).")
    elif rel == p or path.endswith("/" + p):
        deny(f"H2: '{rel}' é protegido — nunca editar (gerado/intocável; §13-H2).")

# 2b. state.yaml da demanda: compara o conteúdo resultante com o atual (o que
#     os leitores veem via yaml.safe_load). Fora das chaves abaixo, só script.
#     Sem diferenciar maiúsculas: no macOS, STATE.YAML é o mesmo arquivo.
STATE_EDITAVEIS = ("ui_impact", "discovery", "pr", "related_to")
if base.lower() == "state.yaml" and "/faber/tasks/" in path.lower():
    SCRIPTS = ("Use os scripts: faber/scripts/gate-set.sh (gates), "
               "faber/scripts/transition.sh (state, history, blocking), "
               "faber/scripts/lane.sh (lane, lane_size) e "
               "faber/scripts/workflow-unlock.sh (workflow_unlock).")
    if not os.path.isfile(path):
        deny("H2: state.yaml novo só nasce pelo faber/scripts/new-task.sh — "
             "não crie a demanda à mão.")
    try:
        import yaml
        with open(path, encoding="utf-8") as fh:
            atual = fh.read()
    except Exception as e:
        deny(f"H2: não consegui ler o state.yaml para conferir a edição "
             f"({e.__class__.__name__}) — edição direta negada. " + SCRIPTS)

    def mapa(texto):
        try:
            d = yaml.safe_load(texto)
        except Exception:
            return None
        return d if isinstance(d, dict) else None

    if data["tool_name"] == "Write":
        novo = ti.get("content") or ""
    else:
        novo = atual
        for e in (ti.get("edits") or [ti]):
            velho = e.get("old_string") or ""
            if velho not in novo:
                novo = None      # a ferramenta falha sozinha, nada muda
                break
            novo = novo.replace(velho, e.get("new_string") or "",
                                -1 if e.get("replace_all") else 1)
    if novo is not None:
        antes, depois = mapa(atual) or {}, mapa(novo)
        if depois is None:
            deny("H2: a edição deixaria o state.yaml com YAML inválido — negada. " + SCRIPTS)
        falta = object()
        mudou = sorted(str(k) for k in set(antes) | set(depois)
                       if k not in STATE_EDITAVEIS
                       and antes.get(k, falta) != depois.get(k, falta))
        if mudou:
            deny(f"H2: edição direta do state.yaml mudaria {', '.join(mudou)} — à mão "
                 f"só mudam {', '.join(STATE_EDITAVEIS)}. " + SCRIPTS)

# 2c. Evidência só cresce; ativação e contrato do modo autônomo (§24)
if fc:
    posix = path.replace(os.sep, "/")
    if fc.EVIDENCIA.search(posix) and os.path.exists(path):
        deny(f"H2: '{rel}' é evidência já gravada — não se edita nem se troca, mesmo a que falhou. "
             "Rode de novo pelo faber/scripts/evidence.sh: ele cria o próximo número.")
    if base == fc.AUTONOMIA:
        deny("H2: a ativação do modo autônomo só muda por faber/scripts/autonomy.sh (§24).")
    if (fc.CONTRATO.search(posix) or "/.ssh/" in posix) and fc.autonomia(cwd):
        deny(f"H2: com o modo autônomo ligado, o contrato e o ~/.ssh não mudam — peça a {OWNER_NOME} "
             "a revisão (faber/scripts/autonomy.sh stop, ajuste e novo \"pode ir\").")

# 3. Workflows do CI — auto-unlock via state.yaml, senão ask
if rel.startswith(".github/workflows/") or "/.github/workflows/" in path:
    if workflow_unlock_autorizado(root):
        allow(f"H2: edição de .github/workflows/ liberada — workflow_unlock autorizado por "
              f"'{OWNER}' no state.yaml da demanda ativa (auto-unlock).")
    if BYPASS:
        deny("H2 (modo bypass): editar .github/workflows/ sem workflow_unlock é negado — "
             f"sem {OWNER_NOME} na tela para confirmar. Peça o unlock no próximo gate "
             f"('faber/scripts/workflow-unlock.sh TASK-XXX --by {OWNER}', decisão de "
             f"{OWNER_NOME}) e siga com o restante da demanda.")
    ask(f"H2: editar .github/workflows/ exige confirmação de {OWNER_NOME}, por execução "
        "(§2/§19). Autorize de vez na demanda com "
        f"'faber/scripts/workflow-unlock.sh TASK-XXX --by {OWNER}' (auto-unlock).")

# 3b. Config de lint ou hook do git existente (FABER_GUARDS_BLOCK: lint-config): aviso;
#     na lista, ask (em bypass, deny). Criar uma config nova é livre.
AVISO = None
GANCHO_GIT = re.compile(r"(^|/)(\.husky/|\.pre-commit-config\.ya?ml$|\.?lefthook[^/]*\.ya?ml$)", re.I)
if fc and os.path.isfile(path) and (fc.LINT_CFG.match(base) or GANCHO_GIT.search(rel)):
    msg = (f"H2: '{rel}' configura o lint: corrija o código, não a regra; mudar a regra "
           "só se a spec pedir (diga no handoff).") if fc.LINT_CFG.match(base) else (
           f"H2: '{rel}' configura os hooks do git (lint e testes antes do commit): corrija o "
           "código, não o hook; mudar o hook só se a spec pedir (diga no handoff).")
    if fc.bloqueia(cfg, "lint-config"):
        deny(msg) if BYPASS else ask(msg)
    AVISO = ("lint-config", msg)

# 4. Guarda-vidas da própria fábrica
if rel == ".claude/settings.json" or rel.startswith(".claude/hooks/") \
   or "/.claude/hooks/" in path or path.endswith("/.claude/settings.json") \
   or rel == "faber/config/faber.env":
    if BYPASS:
        deny("H2 (modo bypass): '.claude/settings.json', '.claude/hooks/' e "
             "'faber/config/faber.env' são os guarda-vidas da fábrica — sem "
             f"{OWNER_NOME} na tela, a edição é negada. Registre a mudança proposta "
             f"como pendência para {OWNER_NOME} no próximo gate e siga.")
    ask("H2: '.claude/settings.json', '.claude/hooks/' e 'faber/config/faber.env' são "
        f"os guarda-vidas da fábrica — edição exige confirmação explícita de {OWNER_NOME} (§19).")

# 5. Imutabilidade de migrations (FABER_MIGRATIONS_DIR)
mig = (cfg.get("FABER_MIGRATIONS_DIR") or "").strip("/")
m = re.match(re.escape(mig) + r"/(\d{8,14})_.+\.sql$", rel) if mig else None
if m and root:
    ts = m.group(1)
    historico = []
    for ref in (f"{REMOTE}/{TRUNK}", f"{REMOTE}/{MAIN}"):
        r = subprocess.run(["git", "ls-tree", "-r", "--name-only", ref, "--", mig],
                           cwd=root, capture_output=True, text=True, timeout=10)
        if r.returncode == 0:
            historico += r.stdout.splitlines()
    if not historico:
        r = subprocess.run(["git", "ls-files", "--", mig],
                           cwd=root, capture_output=True, text=True, timeout=10)
        historico = r.stdout.splitlines() if r.returncode == 0 else []
    historico = set(historico)
    if rel in historico:
        deny(f"H2: '{base}' já está no histórico — migrations aplicadas são imutáveis; "
             "crie uma NOVA migration corretiva (§13-H2).")
    prefixos = set()
    for h in historico:
        pm = re.match(re.escape(mig) + r"/(\d+)_", h)
        if pm:
            prefixos.add(pm.group(1))
    if ts in prefixos:
        deny(f"H2: timestamp {ts} já existe no histórico de migrations — use um "
             "timestamp novo (§13-H2).")

if AVISO:
    fc.avisa(cwd, *AVISO)
sys.exit(0)
PYEOF
