#!/bin/bash
# =============================================================================
# evidence.sh — executa o comando REAL e grava a evidência (zero LLM).
# ARQUITETURA §11 (Skill evidence), §15 ("falsa alegação de execução":
# gates verificam o arquivo, não a narrativa), R6 (limite 2 MB por arquivo).
#
# Uso: evidence.sh <TASK-XXX | pasta-da-demanda> <slug> -- <comando> [args...]
#   <slug>   [a-z0-9-]+ — vira evidence/NN-<slug>.log (NN auto-incrementa)
#   Comando composto (cd, &&, redirecionamento): passe via bash -c, sem "| tail"
#   (o pipe trocaria o exit code do comando pelo do tail):
#     evidence.sh TASK-52 lint -- bash -c "cd web && npm run lint"
#
# O exit code do COMANDO é propagado (permite encadear com &&).
# Saída: sucesso = 1 linha (evidência: <log> …); falha = essa linha + as
# últimas 20 linhas, até 300 bytes cada. O log guarda sempre a saída inteira.
# Log > 2 MB: aviso para NÃO commitar (referenciar no handoff — R6/P3).
# Valor de segredo (token, chave, senha em URL) vira *** no log e na cauda.
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# num hook do git (pre-commit), o comando registrado precisa do índice do commit, que o config.sh tira
GITENV=()
for v in GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; do [ -z "${!v:-}" ] || GITENV+=("$v=${!v}"); done
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install
TASKS="$DIR/../tasks"

uso() { echo "uso: evidence.sh <TASK-XXX|pasta> <slug> -- <comando> [args...]"; exit 1; }
[ $# -ge 4 ] || uso
ALVO="$1"; SLUG="$2"; SEP="$3"; shift 3
[ "$SEP" = "--" ] || uso
printf '%s' "$SLUG" | grep -qE '^[a-z0-9][a-z0-9-]*$' \
  || { echo "ERRO: slug '$SLUG' inválido (use [a-z0-9-], começando por letra/número)"; exit 1; }

if [ -d "$ALVO" ]; then PASTA="$ALVO"
elif [ -d "$TASKS/$ALVO" ]; then PASTA="$TASKS/$ALVO"
else echo "ERRO: pasta da demanda não encontrada ($ALVO)"; exit 1; fi
EV="$PASTA/evidence"; mkdir -p "$EV"

# NN = maior prefixo numérico existente + 1, reservado sob trava (mkdir é
# atômico): dois agentes em paralelo nunca pegam o mesmo NN. A trava só cobre
# escolher o número e criar o log vazio; o comando roda fora dela.
TRAVA="$EV/.nn.lock"; i=0
until mkdir "$TRAVA" 2>/dev/null; do
  [ -w "$EV" ] || { echo "ERRO: sem escrita em $EV"; exit 1; }
  i=$((i+1))
  # ponytail: trava órfã (processo morto nos milissegundos da reserva) cai após ~10s
  [ "$i" -ge 100 ] && { rmdir "$TRAVA" 2>/dev/null; i=0; }
  sleep 0.1
done
NN=$(ls "$EV" 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)-.*/\1/p' | sort -n | tail -1)
NN=$(printf '%02d' $(( 10#${NN:-0} + 1 )))
LOG="$EV/$NN-$SLUG.log"
: > "$LOG"
rmdir "$TRAVA"

INICIO=$(date +%Y-%m-%dT%H:%M:%S%z)
T0=$SECONDS
# Morto no meio (timeout do Bash, Ctrl-C): não deixa o log vazio reservado,
# que o G3 tomaria pela evidência mais recente.
TMP=""
trap 'rm -f "$TMP"; [ -s "$LOG" ] || rm -f "$LOG"' EXIT   # o bash roda o EXIT também no TERM/INT
TMP=$(mktemp) || exit 1

# Executa o comando real; stdout+stderr capturados juntos, na ordem
${GITENV[@]+env "${GITENV[@]}"} "$@" > "$TMP" 2>&1
EXIT=$?
FIM=$(date +%Y-%m-%dT%H:%M:%S%z)
DUR=$(( SECONDS - T0 ))

{
  echo "# ── evidência executada por evidence.sh — NUNCA editar à mão ──"
  echo "# demanda/pasta: $PASTA"
  # uma linha só: quebra de linha no comando plantaria linhas no cabeçalho
  echo "# comando:       $(printf '%s' "$*" | tr '\n\r' '  ')"
  echo "# início:        $INICIO"
  echo "# fim:           $FIM (duração: ${DUR}s)"
  echo "# exit code:     $EXIT"
  # árvore lida depois do comando (pega o --fix do lint): o G3 confere se o log é da versão atual
  echo "# tree:          $(faber_tree "$PASTA" || echo -) (HEAD $(git -C "$PASTA" rev-parse --short HEAD 2>/dev/null))"
  echo "# ────────────────────────────────────────────────────────────────"
  cat "$TMP"
} | "$DIR/diff-scan.sh" --mask > "$LOG"   # segredo vira ***; python falhou = log sem cabeçalho, o G3 recusa

TAM=$(wc -c < "$LOG" | tr -d ' ')
echo "evidência: $LOG (exit=$EXIT, ${DUR}s, ${TAM} bytes)"
if [ "$TAM" -gt 2097152 ]; then
  echo "AVISO R6: log > 2 MB — NÃO commitar; referencie o caminho no handoff" >&2
fi
# sucesso: só a linha acima (o log completo está no arquivo); falha: + a cauda
# (cada linha da cauda cortada em 300 bytes: uma linha gigante não enche o contexto)
[ "$EXIT" -eq 0 ] || tail -20 "$TMP" | "$DIR/diff-scan.sh" --mask | cut -b1-300 | sed 's/^/  │ /'

exit "$EXIT"
