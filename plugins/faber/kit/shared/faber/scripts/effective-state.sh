#!/bin/bash
# =============================================================================
# effective-state.sh — estado efetivo das demandas (zero LLM, sem rede).
# ARQUITETURA §6.3, regra do `done` derivado:
#   o state.yaml entra no trunk com `state: pr-open` (último commit da PR), e só
#   o merge leva um pr-open ao trunk. Logo, cópia do trunk (faber_trunk_ref, das
#   refs locais) em pr-open = PR mergeada = estado efetivo `done`. Na branch da
#   demanda, pr-open continua sendo "aguardando o merge".
# Frescor = último `git fetch`: ref atrasada não deriva. Isso só é seguro para
# quem recusa sem o `done` (close-task.sh); quem age depois da PR mergeada faz
# `git fetch` do trunk antes (open-pr.sh). gate-set/gate-check não fazem: com a
# ref atrasada, aceitam como se a PR ainda estivesse aberta.
# ponytail: uma condição só (trunk em pr-open). Branch empilhada (a pasta chega
# ao trunk pela PR de outra demanda) daria `done` falso com a PR ainda aberta; o
# close-task.sh recusa nesse caso. Se aparecer, some a condição "nenhum commit de
# feature/TASK-N fora do trunk" (git rev-list --count trunk..branch).
#
# Uso: effective-state.sh <TASK-XXX | N | pasta-da-demanda>
#        STATE=<efetivo> · DECLARED=<state da cópia local; sem ela, a do trunk>
#        · DERIVED=yes|no (uma chave por linha)
#      effective-state.sh --all     todas as demandas (locais e do trunk) numa
#        leitura só, uma por linha: TASK-N STATE=… DECLARED=… DERIVED=…
# Exit: 0 ok · 1 uso ou demanda inexistente (sem cópia local nem no trunk).
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"

ALVO="${1:-}"
[ -n "$ALVO" ] || { echo "uso: effective-state.sh <TASK-XXX | N | pasta | --all>" >&2; exit 1; }

# `state:` do nível 0 por grep/sed, não python+yaml: o custo por chamada importa
# (H6, /faber-status). O yaml.safe_dump do transition.sh grava a chave sem aspas e
# os valores são da lista fechada ([a-z-]); comentário do template é ignorado.
if [ "$ALVO" = --all ]; then
  REF=$(faber_trunk_ref "$FABER_ROOT")
  {
    [ -z "$REF" ] || git -C "$FABER_ROOT" grep -E '^state:' "$REF" -- 'faber/tasks/TASK-*/state.yaml' 2>/dev/null \
      | sed "s#^$REF:#T #"
    (cd "$FABER_ROOT" && grep -E '^state:' /dev/null faber/tasks/TASK-*/state.yaml 2>/dev/null | sed 's#^#L #')
  } | sed -nE 's#^([TL]) faber/tasks/(TASK-[^/]+)/state\.yaml:state:[[:space:]]*([a-z-]*).*#\1 \2 \3#p' \
    | awk '{ if (!($2 in v)) { v[$2]; ordem[++n] = $2 } if (!(($1, $2) in s)) s[$1, $2] = $3 }
           END { for (i = 1; i <= n; i++) { t = ordem[i]; d = s["L", t]; if (d == "") d = s["T", t]; if (d == "") continue
                   der = (s["T", t] == "pr-open")
                   print t, "STATE=" (der ? "done" : d), "DECLARED=" d, "DERIVED=" (der ? "yes" : "no") } }' \
    | sort -t- -k2n
  exit 0
fi

if [ -d "$ALVO" ]; then
  PASTA="$ALVO"
else
  N="${ALVO##*-}"
  case "$N" in ''|*[!0-9]*) echo "ERRO: demanda inválida: '$ALVO'" >&2; exit 1 ;; esac
  PASTA="$DIR/../tasks/TASK-$N"
fi
NOME=$(basename "$PASTA")
state_of() { sed -n '/^state:/{s/^state:[[:space:]]*\([a-z-]*\).*/\1/p;q;}'; }

LOCAL=""
[ -f "$PASTA/state.yaml" ] && LOCAL=$(state_of < "$PASTA/state.yaml")
# refs do repositório da pasta (os worktrees compartilham as refs); pasta fora
# de um repositório não deriva
REPO_DIR="$FABER_ROOT"; [ -d "$PASTA" ] && REPO_DIR="$PASTA"
REF=$(faber_trunk_ref "$REPO_DIR"); TRUNK_STATE=""
[ -z "$REF" ] || TRUNK_STATE=$(git -C "$REPO_DIR" show "$REF:faber/tasks/$NOME/state.yaml" 2>/dev/null | state_of)

DECLARED="${LOCAL:-$TRUNK_STATE}"
[ -n "$DECLARED" ] || { echo "ERRO: demanda $NOME não encontrada (nem cópia local nem no trunk)" >&2; exit 1; }

if [ "$TRUNK_STATE" = pr-open ]; then
  printf 'STATE=done\nDECLARED=%s\nDERIVED=yes\n' "$DECLARED"
else
  printf 'STATE=%s\nDECLARED=%s\nDERIVED=no\n' "$DECLARED" "$DECLARED"
fi
