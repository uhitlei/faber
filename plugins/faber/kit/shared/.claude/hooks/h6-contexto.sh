#!/bin/bash
# H6 — SessionStart: injeta contexto mínimo — demandas ativas (state.yaml),
# modo de interação e lembrete das regras invioláveis (§13-H6). Sem demanda
# ativa e com a fábrica já inicializada: silêncio total (economia de contexto,
# §20). Fábrica recém-instalada (bootstrap pendente): aponta para /faber-init.
TMP=$(mktemp) || exit 0
trap 'rm -f "$TMP"' EXIT
cat > "$TMP"
python3 - "$TMP" "$(cd "$(dirname "$0")" && pwd)" <<'PYEOF'
import glob, json, os, re, subprocess, sys

sys.path.insert(0, sys.argv[2])
try:
    import faber_config as fc
except Exception:
    fc = None
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    data = {}
cwd = data.get("cwd") or os.getcwd()
cfg = fc.carregar(cwd) if fc else {}
root = cfg.get("_root") or cwd
owner = cfg.get("FABER_OWNER_NAME", "Owner")
interacao = cfg.get("FABER_INTERACTION", "gates")
trunk = cfg.get("FABER_TRUNK", "develop"); main = cfg.get("FABER_MAIN", "main")

# autoteste: 2 casos de H1 e 2 de H2, em paralelo (~0,2 s), chamando os arquivos desta pasta; a ligação
# deles no .claude/settings.json é conferida à parte, logo abaixo.
from concurrent.futures import ThreadPoolExecutor; modo = data.get("permission_mode")
CASOS = [("h1-bash-guard.sh", "Bash", {"command": f"git push {cfg.get('FABER_REMOTE', 'origin')} {trunk}"}, "deny"),
         ("h1-bash-guard.sh", "Bash", {"command": "git status"}, "pass"),
         ("h2-write-guard.sh", "Write", {"file_path": os.path.join(root, "faber/tasks/TASK-0/state.yaml"), "content": "state: done\n"}, "deny"),
         ("h2-write-guard.sh", "Write", {"file_path": os.path.join(root, "faber-autoteste.txt"), "content": "x"}, "pass")]
def _decisao(caso):
    try:
        r = subprocess.run([os.path.join(sys.argv[2], caso[0])], capture_output=True, text=True, timeout=5,
                           input=json.dumps({"tool_name": caso[1], "tool_input": caso[2], "cwd": cwd, "permission_mode": modo}))
        return json.loads(r.stdout)["hookSpecificOutput"]["permissionDecision"] if r.stdout.strip() else "pass"
    except subprocess.TimeoutExpired:  # máquina carregada: lento não é decisão errada, não alarma
        return None
    except Exception as e:
        return "erro " + type(e).__name__
with ThreadPoolExecutor(4) as ex:
    obtidos = list(ex.map(_decisao, CASOS))
falhas = [f"{c[0]} em '{c[2].get('command') or os.path.relpath(c[2]['file_path'], root)}': esperado {c[3]}, obtido {o}"
          for c, o in zip(CASOS, obtidos) if o not in (c[3], None)]
# ligação: PreToolUse do .claude/settings.json com matcher que cobre a ferramenta (settings.local.json não conta)
try:
    pre = json.load(open(os.path.join(root, ".claude", "settings.json"), encoding="utf-8"))["hooks"]["PreToolUse"]
    pre = [(str(e.get("matcher") or ""), " ".join(str(h.get("command", "")) for h in e.get("hooks") or []))
           for e in pre]
except Exception:
    pre = None
    falhas.append("'.claude/settings.json' ausente, inválido ou sem hooks.PreToolUse")


def _cobre(m, ferramenta):
    try:
        return m in ("", "*") or bool(re.fullmatch(m, ferramenta))
    except re.error:
        return False


for hook, ferramenta in (("h1-bash-guard.sh", "Bash"), ("h2-write-guard.sh", "Write"), ("h2-write-guard.sh", "Edit")):
    if pre is not None and not any(_cobre(m, ferramenta) and hook in c for m, c in pre):
        falhas.append(f"{hook} não está ligado a {ferramenta} no PreToolUse do .claude/settings.json")
if not fc:  # H1/H2 também caem nos padrões e ignoram o faber.env (trunk, remote, confirmações)
    falhas.append("faber_config.py não importa")
if falhas:
    print(f"⚠️ Fábrica: AUTOTESTE DOS HOOKS FALHOU — {'; '.join(falhas)}. H1/H2 podem não estar protegendo: "
          f"avise {owner} antes de qualquer outra ação e rode `bash .claude/hooks/test-h1-h2.sh`.")

# bootstrap pendente? (install.sh grava faber/bootstrap/CONTEXT.md; /faber-init o conclui)
ctx = os.path.join(root, "faber", "bootstrap", "CONTEXT.md")
if os.path.isfile(ctx):
    try:
        pendente = "status: pending" in open(ctx, encoding="utf-8").read()
    except Exception:
        pendente = False
    if pendente:
        print("🏭 Fábrica instalada, bootstrap PENDENTE — rode /faber-init para gerar "
              "specs/ARQUITETURA a partir do contexto detectado (faber/bootstrap/CONTEXT.md).")
        print(f"Modo de interação: {interacao}. Aprovador humano: {owner}.")
        sys.exit(0)

ativas = []
try:
    import yaml
    for p in sorted(glob.glob(os.path.join(root, "faber", "tasks", "TASK-*", "state.yaml"))):
        try:
            d = yaml.safe_load(open(p))
        except Exception:
            continue
        if d.get("state") not in ("done", "cancelled"):
            ativas.append(f"{d.get('task')} [{d.get('state')}] {str(d.get('title') or '')[:40]}")
except Exception:
    sys.exit(0)
if not ativas:
    sys.exit(0)

try:
    r = subprocess.run(["git", "symbolic-ref", "--short", "HEAD"],
                       cwd=cwd, capture_output=True, text=True, timeout=5)
    branch = r.stdout.strip() or "?"
except Exception:
    branch = "?"

print("🏭 Fábrica — demandas ativas: " + " · ".join(ativas))
print(f"Branch atual: {branch}. Retome com /faber-resume TASK-XXX (contexto vem do disco). "
      f"Modo de interação: {interacao}.")
print(f"Lembretes: nunca {trunk}/{main}/produção; evidência executada antes de concluir; "
      f"gates G1/G6/G8 só com {owner} (/faber-approve); transições só via transition.sh.")
sys.exit(0)
PYEOF
