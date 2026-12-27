#!/bin/bash
# =============================================================================
# gate-set.sh — registra o resultado de um gate no state.yaml (zero LLM).
# ARQUITETURA §18. A validade fina (aprovador por gate, evidência de G3/G5)
# é imposta pelo gate-check.sh na transição; aqui vai a defesa de primeira
# linha: gates humanos (G1/G6/G8) só aceitam --by <owner> (_schema.owner) e
# G3 approved só com o gate-check de developed liberado. Exceção única: G1 com
# --by contract --delivery <entrega>, se o contrato de autonomia (§24) está ativo e
# intacto nesta árvore (lib/autonomy.py); o gate guarda o hash do contrato.
#
# Uso: gate-set.sh <TASK-XXX> <G1..G9> <pending|approved|rejected|not-applicable>
#                  --by <aprovador> [--evidence <path|url>] [--note "..."] [--delivery <entrega>]
# Exit: 0 ok · 1 uso/validação · 2 falha git.
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Guarda estrita: sem faber/config/faber.env a fabrica nao foi instalada nesta
# arvore, e operar com defaults produziria gates contra a configuracao errada.
[ "${FABER_SKIP_INSTALL_CHECK:-0}" = "1" ] || [ -f "$DIR/../config/faber.env" ] || {
  echo "ERRO: Faber nao esta instalado nesta arvore (falta faber/config/faber.env)." >&2
  echo "      instale com:  /faber:install   (plugin do Claude Code)" >&2
  exit 1; }
TEMPLATE="$DIR/../templates/state.template.yaml"
BOARD="$DIR/board.sh"
TASKS="$DIR/../tasks"

uso() { echo "uso: gate-set.sh <TASK-XXX> <G1..G9> <pending|approved|rejected|not-applicable> --by <aprovador> [--evidence x] [--note \"...\"] [--delivery V1]"; exit 1; }
[ $# -ge 3 ] || uso
TASK="$1"; GATE="$2"; STATUS="$3"; shift 3
POR=""; EVIDENCIA=""; OBS=""; ENTREGA=""
while [ $# -gt 0 ]; do
  case "$1" in
    --by)       POR="${2:?}"; shift 2 ;;
    --evidence) EVIDENCIA="${2:?}"; shift 2 ;;
    --note)       OBS="${2:?}"; shift 2 ;;
    --delivery)   ENTREGA="${2:?}"; shift 2 ;;
    *) uso ;;
  esac
done
[ -n "$POR" ] || { echo "ERRO: --by <aprovador> é obrigatório"; exit 1; }
# Demanda em done (declarado ou derivado: PR mergeada) não recebe gate: o commit
# cairia numa branch já mergeada. G8/G9 vão na issue (close-task.sh).
# Sem fetch: com a ref do trunk atrasada o derivado não aparece e o gate passa.
if "$DIR/effective-state.sh" "$TASKS/$TASK" 2>/dev/null | grep -qx 'STATE=done'; then
  echo "ERRO: $TASK já está em done (declarado ou PR mergeada) — gate não é registrado depois do merge; feche com faber/scripts/close-task.sh $TASK"
  exit 1
fi
# G3 é o juiz objetivo: approved só com o gate-check de developed liberado.
if [ "$GATE" = G3 ] && [ "$STATUS" = approved ]; then
  GC_OUT=$("$DIR/gate-check.sh" "$TASK" developed 2>&1) || {
    printf '%s\n' "$GC_OUT" | grep '^BLOQUEIO'
    echo "ERRO: G3 só é aprovado com faber/scripts/gate-check.sh $TASK developed liberado"; exit 1; }
fi

STATE="$TASKS/$TASK/state.yaml"
[ -f "$STATE" ] || { echo "ERRO: $STATE não existe"; exit 1; }
N="${TASK##TASK-}"

python3 - "$TEMPLATE" "$STATE" "$GATE" "$STATUS" "$POR" "$EVIDENCIA" "$OBS" "$DIR" "$ENTREGA" <<'PY' || exit 1
import os, sys, yaml
from datetime import datetime
schema = yaml.safe_load(open(sys.argv[1]))["_schema"]
owner = schema.get("owner") or "owner"
gate, status, por = sys.argv[3], sys.argv[4], sys.argv[5]
if gate not in schema["gates"]:
    print(f"ERRO: gate '{gate}' inválido ({schema['gates']})"); sys.exit(1)
if status not in schema["gate_status"]:
    print(f"ERRO: status '{status}' inválido ({schema['gate_status']})"); sys.exit(1)
contrato = por == "contract" and por != owner
if contrato and (gate, status) != ("G1", "approved"):
    print("ERRO: o contrato de autonomia só aprova o G1 (§24)"); sys.exit(1)
if gate in schema["human_gates"] and status == "approved" and por != owner and not contrato:
    print(f"ERRO: {gate} é gate humano — só '{owner}' aprova (§15), não '{por}'"); sys.exit(1)
d = yaml.safe_load(open(sys.argv[2]))
g = d["gates"][gate]
if gate == "G1":
    from pathlib import Path
    for k in ("contract_hash", "delivery"):
        g.pop(k, None)
    if contrato:
        try:
            sys.path.insert(0, str(Path(sys.argv[8]) / "lib"))
            from autonomy import approve_g1
            g.update(approve_g1(Path(sys.argv[8]).parents[1], d, sys.argv[9], os.path.dirname(os.path.abspath(sys.argv[2]))))
        except Exception as exc:
            print(f"ERRO: G1 por contrato: {exc}"); sys.exit(1)
    folder = Path(sys.argv[2]).parent
    cfg = d.get("discovery")
    if cfg is not None and (not isinstance(cfg, dict) or type(cfg.get("required")) is not bool):
        print("ERRO: discovery.required deve ser booleano"); sys.exit(1)
    if (folder / "requirements").exists() or (cfg and cfg["required"]):
        if status == "approved":
            try:
                sys.path.insert(0, str(Path(sys.argv[8]) / "lib"))
                from requirements import delivery_hash
                g["requirements_hash"] = delivery_hash(folder)
            except Exception as exc:
                print(f"ERRO: discovery: {exc}"); sys.exit(1)
        else:
            g.pop("requirements_hash", None)
g.update(status=status, approver=(por if status != "pending" else None),
         at=datetime.now().astimezone().isoformat(timespec="seconds"),
         evidence=(sys.argv[6] or g.get("evidence")), note=(sys.argv[7] or g.get("note")))
d["updated_at"] = g["at"]
with open(sys.argv[2] + ".tmp", "w", encoding="utf-8") as f:
    yaml.safe_dump(d, f, allow_unicode=True, sort_keys=False)
os.replace(sys.argv[2] + ".tmp", sys.argv[2])
print(f"{gate} ({g['name']}): {status} por {por}")
PY
RC=$?; [ $RC -eq 0 ] || exit $RC

# shellcheck disable=SC2015  # o || cobre a falha do add e a do commit, de propósito
git add "$STATE" && git commit -q -m "chore($TASK): $GATE $STATUS por $POR" \
  || { echo "ERRO: commit falhou"; exit 2; }
"$BOARD" comment "$N" "🏭 **$TASK**: gate **$GATE** → \`$STATUS\` (por: $POR${EVIDENCIA:+; evidência: $EVIDENCIA})" \
  || echo "AVISO: comentário não postado"
echo "OK: $GATE=$STATUS registrado e commitado"
