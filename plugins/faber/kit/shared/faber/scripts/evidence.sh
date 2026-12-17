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

# NN = maior prefixo numérico + 1, reservado com uma ficha (pasta vazia) por
# número, que nunca é devolvida: dois agentes em paralelo não pegam o mesmo NN.
# os.mkdir e não o comando mkdir: o do uutils (Ubuntu 26.04) pode sair 0 para dois
# processos que criam a mesma pasta. O git ignora pasta vazia.
NN=$(python3 - "$EV" <<'PY'
import os, re, sys
ev = sys.argv[1]
n = 1 + max([int(m.group(1)) for m in (re.match(r"([0-9]+)-", f) for f in os.listdir(ev)) if m], default=0)
while True:
    try:
        os.mkdir(os.path.join(ev, f".nn-{n}"))
        break
    except FileExistsError:
        n += 1
print(f"{n:02d}")
PY
) || { echo "ERRO: não consegui reservar um número em $EV"; exit 1; }
LOG="$EV/$NN-$SLUG.log"
: > "$LOG"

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
