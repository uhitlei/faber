#!/bin/bash
# =============================================================================
# merge-pr.sh — merge automático no trunk, por contrato (zero LLM). ARQUITETURA §24.
# O único caminho de merge do agente: `gh pr merge` segue negado pelo H1, e a branch
# de produção nunca é aceita. A lógica vive em lib/merge_pr.py.
#
# Uso (da raiz): merge-pr.sh <TASK-XXX>            confere tudo, publica a tag
#                                  faber/before-TASK-XXX, faz o merge commit e
#                                  roda o close-task.sh
#                merge-pr.sh <TASK-XXX> --check    só confere; não altera nada
#                merge-pr.sh <TASK-XXX> --undo --reason "..."
#                                  abre a PR que desfaz só esta demanda (revert do
#                                  merge commit); o trunk nunca é reescrito e o merge
#                                  dessa PR é do Owner. Não depende do contrato
# Recusa (lista tudo): contrato inativo ou sem merge.automatic: true · base que não é o
#   trunk · estado fora de pr-open ou gate G1–G7 pendente · CI vermelho · branch
#   atrás do trunk · diff em .github/, .claude/ ou faber/ (fora da pasta da demanda) ·
#   migration sem rollback · conflito ou proteção de branch. Nunca usa --admin.
# Exit: 0 ok · 1 uso ou BLOQUEIO, nada mergeado · 3 ainda não dá para decidir (CI
#       rodando, sem rede/gh): reexecute · 4 mergeada, falta fechar: reexecute.
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install

uso() { echo "uso: merge-pr.sh <TASK-XXX> [--check | --undo --reason \"...\"]"; exit 1; }
[ $# -ge 1 ] || uso
N="${1#TASK-}"; shift
case "$N" in ''|*[!0-9]*) uso ;; esac
ACAO=merge; MOTIVO=""
case "${1:-}" in
  '') [ $# -eq 0 ] || uso ;;
  --check) [ $# -eq 1 ] || uso; ACAO=check ;;
  --undo) { [ $# -eq 3 ] && [ "$2" = "--reason" ] && [ -n "$3" ]; } || uso; ACAO=undo; MOTIVO="$3" ;;
  *) uso ;;
esac
[ "$FABER_GH" = on ] || { echo "BLOQUEIO: FABER_GH=off — o merge automático depende do GitHub"; exit 1; }
FABER_REPO=$(faber_gh_repo) || { echo "ERRO: não descobri owner/repo (defina FABER_GH_REPO)"; exit 1; }
export FABER_REPO FABER_REMOTE FABER_TRUNK FABER_MAIN FABER_OWNER_NAME FABER_MIGRATIONS_DIR
exec python3 "$DIR/lib/merge_pr.py" "$FABER_ROOT" "$ACAO" "TASK-$N" "$MOTIVO"
