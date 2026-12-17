#!/bin/bash
# =============================================================================
# review-diff.sh — diff da revisão sem ruído (zero LLM).
# Uso: review-diff.sh [BASE]      BASE padrão: <FABER_REMOTE>/<FABER_TRUNK> (com fetch;
#   fetch falhou = erro: diff contra base velha não vale; passe a BASE à mão)
#   rode via evidence.sh:  evidence.sh TASK-XXX diff -- faber/scripts/review-diff.sh
# Imprime: 0) "aviso: <slug> <arquivo>:<linha> …" do diff-scan.sh (branch feature/TASK-N);
#          1) git diff --stat de TODOS os arquivos mudados (BASE...HEAD);
#          2) "omitido do diff: <arquivo> (+N −M)" para lockfiles e gerados;
#          3) o diff completo dos demais arquivos.
# Excluídos: lockfiles, *.min.js, *.min.css, *.map, *.snap, faber/tasks/ (logs e
# handoffs: o revisor lê pelo caminho) e os padrões de FABER_REVIEW_DIFF_EXCLUDE
# (faber.env, separados por vírgula).
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install
case "$(pwd -P)/" in ("$FABER_ROOT"/.claude/worktrees/*)
  echo "ERRO: este script é o da raiz e mediria a raiz; rode o faber/scripts/review-diff.sh deste worktree." >&2; exit 2 ;;
esac
cd "$FABER_ROOT" || exit 1   # pathspecs e globs valem a partir da raiz, não do cwd

if [ $# -ge 1 ]; then BASE="$1"
else
  BASE="$FABER_REMOTE/$FABER_TRUNK"
  git fetch -q "$FABER_REMOTE" "$FABER_TRUNK" || {
    echo "ERRO: git fetch $FABER_REMOTE $FABER_TRUNK falhou; sem ele o diff seria contra uma base velha." >&2
    echo "      passe a BASE à mão:  review-diff.sh <BASE>" >&2
    exit 1; }
fi
FAIXA="$BASE...HEAD"

set -f   # os padrões não podem virar nomes de arquivo do diretório atual
INC=(); EXC=()
IFS=','
for p in package-lock.json yarn.lock pnpm-lock.yaml bun.lockb Cargo.lock poetry.lock \
         uv.lock composer.lock Gemfile.lock go.sum '*.min.js' '*.min.css' '*.map' '*.snap' 'faber/tasks/**' \
         ${FABER_REVIEW_DIFF_EXCLUDE:-}; do
  p=$(printf '%s' "$p" | sed 's/^ *//; s/ *$//'); [ -n "$p" ] || continue
  case "$p" in (*/*) ;; (*) p="**/$p" ;; esac   # sem barra: vale em qualquer pasta
  INC+=(":(glob)$p"); EXC+=(":(exclude,glob)$p")
done
unset IFS; set +f

# avisos do diff-scan.sh no topo (demanda pela branch feature/TASK-N): o revisor
# confirma cada um como achado ou descarta em uma linha
TASK=$(git rev-parse --abbrev-ref HEAD 2>/dev/null | sed -n 's#^feature/\(TASK-[0-9][0-9]*\)$#\1#p')
[ -z "$TASK" ] || "$DIR/diff-scan.sh" "$TASK" 2>&1 | sed 's/^/aviso: /'
# core.quotepath=off: nome com acento sai legível, sem aspas nem escape octal
git -c core.quotepath=off diff --stat "$FAIXA" || exit $?
git -c core.quotepath=off diff --numstat "$FAIXA" -- "${INC[@]}" | while IFS="$(printf '\t')" read -r mais menos arq; do
  if [ "$mais" = - ]; then echo "omitido do diff: $arq (binário)"
  else echo "omitido do diff: $arq (+$mais −$menos)"; fi
done
echo
git -c core.quotepath=off diff "$FAIXA" -- . "${EXC[@]}"
