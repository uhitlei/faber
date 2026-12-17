#!/bin/bash
# =============================================================================
# transition.sh — executa uma transição de estado completa (zero LLM).
# ARQUITETURA §6.2: toda transição = gate-check OK + state.yaml atualizado e
# COMMITADO + comentário-padrão na issue + board movido — tudo num só script.
#
# Uso: transition.sh <TASK-XXX> <estado-destino> [--reason "..."] [--by <quem>]
#                   [--pr <numero|url>]
#   --reason  obrigatório p/ regressão, blocked e cancelled (gate-check exige)
#   --by     quem executa a transição (default: cto)
#   --pr      número/URL da PR — usado na transição para pr-open (gate-check
#             exige campo `pr` preenchido; se já estiver no state, é opcional)
#
# Via rápida (lane: fast): de developed a pr-open roda antes lane.sh check.
# developed e ready-for-pr: avisa se outra demanda altera os mesmos arquivos
# (worktree.sh overlap). done: roda FABER_CMD_SMOKE, se houver (vermelho só avisa).
#
# Exit: 0 ok · 1 bloqueada pelo gate-check/lane.sh ou uso incorreto · 2 falha git.
# (Falha de board/issue = aviso, não bloqueia — R4.)
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Guarda estrita: sem faber/config/faber.env a fabrica nao foi instalada nesta
# arvore, e operar com defaults produziria gates contra a configuracao errada.
[ "${FABER_SKIP_INSTALL_CHECK:-0}" = "1" ] || [ -f "$DIR/../config/faber.env" ] || {
  echo "ERRO: Faber nao esta instalado nesta arvore (falta faber/config/faber.env)." >&2
  echo "      instale com:  /faber:install   (plugin do Claude Code)" >&2
  exit 1; }
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
GC="$DIR/gate-check.sh"
BOARD="$DIR/board.sh"
TASKS="$DIR/../tasks"

uso() { echo "uso: transition.sh <TASK-XXX> <estado-destino> [--reason \"...\"] [--by <quem>] [--pr <url>]"; exit 1; }
[ $# -ge 2 ] || uso
TASK="$1"; DESTINO="$2"; shift 2
REASON=""; POR="cto"; PR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --reason) REASON="${2:?--reason exige texto}"; shift 2 ;;
    --by)    POR="${2:?--by exige valor}"; shift 2 ;;
    --pr)     PR="${2:?--pr exige numero/url}"; shift 2 ;;
    *) uso ;;
  esac
done

PASTA="$TASKS/$TASK"
STATE="$PASTA/state.yaml"
[ -f "$STATE" ] || { echo "ERRO: $STATE não existe"; exit 1; }
N="${TASK##TASK-}"
ATUAL=$(python3 -c "import yaml,sys;print(yaml.safe_load(open(sys.argv[1]))['state'])" "$STATE")
# via rápida (§14): de developed a pr-open, o diff real é medido aqui — o único
# caminho que muda o estado. Estourou → lane.sh promove (volta a refinement).
case "$DESTINO" in
  (developed|code-review|validation|my-review|ready-for-pr|pr-open)
    if [ "$(python3 -c "import yaml,sys;print(yaml.safe_load(open(sys.argv[1])).get('lane'))" "$STATE")" = fast ]; then
      "$DIR/lane.sh" "$TASK" check || { echo "BLOQUEIO: via rápida (lane.sh check, acima)"; exit 1; }
    fi ;;
esac
# cópia para desfazer o rascunho se o gate-check bloquear: voltar ao commit
# (git checkout) apagaria o que ainda não foi commitado, como as invocations
# que o H5 grava — e o limite de repetições zeraria a cada bloqueio.
ORIG=$(mktemp) || exit 2
trap 'rm -f "$ORIG"' EXIT
cp "$STATE" "$ORIG"

# blocked: bloqueio precisa estar gravado ANTES do gate-check (que o valida)
# ponytail: state.yaml é gravado em .tmp + rename (nunca fica pela metade); uma falha deixa
# o .tmp até a próxima gravação, e duas gravações simultâneas ainda podem perder uma (sem lock).
if [ "$DESTINO" = "blocked" ]; then
  [ -n "$REASON" ] || { echo "ERRO: blocked exige --reason (§6.2)"; exit 1; }
  python3 - "$STATE" "$REASON" "$ATUAL" <<'PY'
import os, sys, yaml
from datetime import datetime
d = yaml.safe_load(open(sys.argv[1]))
d["blocking"] = {"reason": sys.argv[2],
                 "since": datetime.now().astimezone().isoformat(timespec="seconds"),
                 "previous_state": sys.argv[3]}
with open(sys.argv[1] + ".tmp", "w", encoding="utf-8") as f:
    yaml.safe_dump(d, f, allow_unicode=True, sort_keys=False)
os.replace(sys.argv[1] + ".tmp", sys.argv[1])
PY
fi

# pr-open: grava o campo `pr` como rascunho ANTES do gate-check, que
# exige `pr` preenchido. Mesmo padrão do bloqueio; mesmo rollback se bloquear.
if [ "$DESTINO" = "pr-open" ] && [ -n "$PR" ]; then
  python3 - "$STATE" "$PR" <<'PY'
import os, sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
d["pr"] = sys.argv[2]
with open(sys.argv[1] + ".tmp", "w", encoding="utf-8") as f:
    yaml.safe_dump(d, f, allow_unicode=True, sort_keys=False)
os.replace(sys.argv[1] + ".tmp", sys.argv[1])
PY
fi

# gate-check: nenhuma transição sem ele (§6.2). Bloqueou → desfaz o rascunho.
OUT=$("$GC" "$TASK" "$DESTINO" ${REASON:+--reason "$REASON"}); RC=$?
printf '%s\n' "$OUT"
if [ "$RC" -ne 0 ]; then
  cp "$ORIG" "$STATE"
  exit 1
fi

# smoke pós-merge (FABER_CMD_SMOKE vazio = desligado): roda ao entrar em done e
# vai no commit da transição. Vermelho avisa, não segura — o código já está no trunk.
SMOKE=""; SMOKE_LOG=""
if [ "$DESTINO" = "done" ] && [ -n "$FABER_CMD_SMOKE" ]; then
  SOUT=$("$DIR/evidence.sh" "$TASK" smoke -- bash -c "$FABER_CMD_SMOKE" 2>&1) && SMOKE="smoke: ok" || SMOKE="smoke: FALHOU"
  SMOKE_LOG=$(printf '%s\n' "$SOUT" | sed -n 's/^evidência: \(.*\) (exit=.*/\1/p' | tail -1)
  SMOKE="$SMOKE (evidence/${SMOKE_LOG##*/})"
fi

# aplica a transição no state.yaml
python3 - "$STATE" "$ATUAL" "$DESTINO" "$POR" "$REASON" <<'PY' || exit 2
import os, sys, yaml
from datetime import datetime
d = yaml.safe_load(open(sys.argv[1]))
agora = datetime.now().astimezone().isoformat(timespec="seconds")
d["history"] = (d.get("history") or []) + [{
    "from_state": sys.argv[2], "to_state": sys.argv[3], "at": agora,
    "by": sys.argv[4], "reason": sys.argv[5] or None}]
d["state"] = sys.argv[3]
d["updated_at"] = agora
if sys.argv[2] == "blocked" and sys.argv[3] != "blocked":
    d["blocking"] = None          # saiu do bloqueio: origem alcançada
with open(sys.argv[1] + ".tmp", "w", encoding="utf-8") as f:
    yaml.safe_dump(d, f, allow_unicode=True, sort_keys=False)
os.replace(sys.argv[1] + ".tmp", sys.argv[1])
PY

# avisos do gate-check (AVISO[slug]) ficam no log.md da demanda: diff-scan.sh --report os conta
AVL=$(printf '%s\n' "$OUT" | grep '^AVISO\[')
AV=""
if [ -n "$AVL" ]; then
  QUANDO=$(date +%Y-%m-%dT%H:%M:%S%z)
  printf '%s\n' "$AVL" | while IFS= read -r L; do printf -- '- %s %s -> %s %s\n' "$QUANDO" "$TASK" "$DESTINO" "$L"; done >> "$PASTA/log.md"
  AV=$(printf '%s\n' "$AVL" | sed 's/^AVISO\[\([a-z-]*\)\].*/\1/' | sort -u | paste -sd, -)
  git add "$PASTA/log.md" || exit 2
fi

git add "$STATE" ${SMOKE_LOG:+"$SMOKE_LOG"} && git commit -q -m "chore($TASK): transição $ATUAL -> $DESTINO${REASON:+ — $REASON}" \
  || { echo "ERRO: commit da transição falhou"; exit 2; }
echo "state: $ATUAL -> $DESTINO (commit $(git log --oneline -1 | cut -d' ' -f1))"
[ -z "$SMOKE" ] || echo "$SMOKE"
case "$SMOKE" in (*FALHOU*) echo "AVISO: o smoke falhou depois do merge — a demanda fecha assim mesmo; avise $FABER_OWNER_NAME e proponha /faber-bug vinculado a $TASK." ;; esac
AVISO=""
case "$DESTINO" in (developed|ready-for-pr) AVISO=$("$DIR/worktree.sh" overlap "$TASK" 2>/dev/null || true) ;; esac
[ -z "$AVISO" ] || echo "$AVISO"

# projeções issue/board (falha = aviso; reconciliáveis depois — R4)
"$BOARD" move "$N" "$DESTINO" || echo "AVISO: board não movido (board.sh move $N $DESTINO)"
"$BOARD" comment "$N" "🏭 **$TASK**: \`$ATUAL\` → \`$DESTINO\`${REASON:+ — motivo: $REASON} (gate-check: liberada; por: $POR)${AV:+ · avisos: $AV}${SMOKE:+ — $SMOKE}${AVISO:+ — $AVISO}" \
  || echo "AVISO: comentário não postado"

echo "OK: $TASK agora em '$DESTINO'"