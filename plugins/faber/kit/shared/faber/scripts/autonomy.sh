#!/bin/bash
# =============================================================================
# autonomy.sh — liga, desliga e confere o contrato de autonomia (zero LLM).
# ARQUITETURA §24. O contrato é faber/autonomy/contract.yaml (modelo em
# faber/templates/contract.template.yaml); a lógica vive em lib/autonomy.py.
#
# Uso: autonomy.sh check               o que falta para o "pode ir" (não liga nada)
#      autonomy.sh start --by <owner>  o "pode ir": o H1 pede confirmação ao Owner;
#                                      aplica `config` no faber.env, commita e ativa
#      autonomy.sh stop                desliga (sempre livre)
#      autonomy.sh status              AUTONOMY=on|off|invalid e o resumo do contrato
# Exit: 0 ok · 1 uso ou BLOQUEIO (lista tudo o que falta).
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install

uso() { echo "uso: autonomy.sh {check|start --by <owner>|stop|status}"; exit 1; }
ACAO="${1:-}"; POR=""
case "$ACAO" in
  check|stop|status) [ $# -eq 1 ] || uso ;;
  start) { [ $# -eq 3 ] && [ "$2" = "--by" ]; } || uso; POR="$3" ;;
  *) uso ;;
esac
export FABER_OWNER FABER_TRUNK FABER_MAIN FABER_BYPASS FABER_INTERACTION FABER_GH
REPO=$(faber_gh_repo) || REPO=""
export REPO
exec python3 "$DIR/lib/autonomy.py" "$FABER_ROOT" "$ACAO" "$POR"
