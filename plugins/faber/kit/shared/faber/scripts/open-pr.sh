#!/bin/bash
# =============================================================================
# open-pr.sh — abre a PR única da demanda (zero LLM). ARQUITETURA §5/§6.3.
# A PR nasce de uma ponta que JÁ diz `state: pr-open`: o merge leva esse registro
# ao trunk e o estado efetivo vira `done` (effective-state.sh). Nenhum commit
# depois da criação da PR — fecha a corrida "mergeada antes do pr-open".
#
# Ordem (cada passo só roda se o anterior passou):
#   1. HEAD em feature/TASK-N, árvore limpa, pr.md commitado e não vazio;
#   2. fetch do trunk; já mergeada (done efetivo) → recusa;
#   3. estado ≠ pr-open → transition.sh TASK-N pr-open [--doc-sync-na] (o
#      gate-check confere G7 e a consolidação documental; bloqueou → nada é
#      commitado). Já em pr-open → pula (reexecução);
#   4. publica a branch (sem força) e confere: ponta remota = HEAD local;
#   5. reusa a PR aberta da branch ou cria (gh pr create --body-file pr.md);
#   6. comenta o link na issue; confere HEAD inalterado; imprime PR=<url>.
# FABER_GH=off: passos 1 a 4 iguais (sem remoto configurado, nem fetch nem
#   publicação) e imprime PR=manual — o Owner abre a PR (corpo: pr.md) ou faz o
#   merge commit de feature/TASK-N no trunk.
# Reexecutar é seguro. Nunca faz merge (G8 é do Owner, no GitHub).
#
# Uso (no worktree da demanda):
#   open-pr.sh <TASK-XXX> --title "tipo(escopo): resumo (TASK-XXX)" [--no-docs "<motivo>"]
#   --no-docs  demanda sem impacto em specs/ (decisão do CTO): repassa
#              --doc-sync-na ao transition.sh
# Exit: 0 ok · 1 uso, pré-condição ou gate-check · 2 falha de git (fetch/push/ponta)
#       · 3 falha do gh (pr-open já publicado; reexecute).
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install

uso() { echo "uso: open-pr.sh <TASK-XXX> --title \"...\" [--no-docs \"<motivo>\"]"; exit 1; }
[ $# -ge 1 ] || uso
N="${1#TASK-}"; shift
case "$N" in ''|*[!0-9]*) uso ;; esac
TASK="TASK-$N"; BRANCH="feature/$TASK"
TITLE=""; NO_DOCS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --title)   TITLE="${2:?--title exige texto}"; shift 2 ;;
    --no-docs) NO_DOCS="${2:?--no-docs exige o motivo}"; shift 2 ;;
    *) uso ;;
  esac
done
[ -n "$TITLE" ] || { echo "ERRO: --title é obrigatório"; exit 1; }
case "$TITLE" in (*$'\n'*|*$'\r'*) echo "ERRO: --title com quebra de linha"; exit 1 ;; esac
[ "${#TITLE}" -le 256 ] || { echo "ERRO: --title com mais de 256 caracteres"; exit 1; }

# o state.yaml lido/transicionado é o do checkout deste script: tem de ser o corrente
TOPO=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "ERRO: fora de um repositório git"; exit 1; }
[ "$FABER_ROOT" = "$(cd "$TOPO" && pwd -P)" ] \
  || { echo "ERRO: este open-pr.sh não é do checkout corrente ($TOPO) — rode faber/scripts/open-pr.sh no worktree da demanda"; exit 1; }
PASTA="$DIR/../tasks/$TASK"; BODY="$PASTA/pr.md"
[ "$(git symbolic-ref --short -q HEAD)" = "$BRANCH" ] \
  || { echo "ERRO: rode na branch $BRANCH (HEAD: $(git symbolic-ref --short -q HEAD || echo destacado))"; exit 1; }
[ -z "$(git status --porcelain)" ] \
  || { echo "ERRO: árvore com mudança não commitada — commite antes (nada entra na branch depois da PR)"; exit 1; }
if [ ! -s "$BODY" ] || ! git ls-files --error-unmatch "$BODY" >/dev/null 2>&1; then
  echo "ERRO: faber/tasks/$TASK/pr.md ausente, vazio ou não commitado (é o corpo da PR)"; exit 1
fi
REPO=""; TEM_REMOTO=1
if [ "$FABER_GH" = on ]; then
  REPO=$(faber_gh_repo) || { echo "ERRO: não descobri owner/repo (defina FABER_GH_REPO)"; exit 1; }
else
  git remote get-url "$FABER_REMOTE" >/dev/null 2>&1 || TEM_REMOTO=0
fi

# ref do trunk fresca: atrasada, o done derivado não apareceria e o push abaixo
# recriaria a branch remota já mergeada (o GitHub pode tê-la apagado no merge)
[ "$TEM_REMOTO" -eq 0 ] || git fetch -q "$FABER_REMOTE" "$FABER_TRUNK" || { echo "ERRO: git fetch de $FABER_REMOTE/$FABER_TRUNK falhou"; exit 2; }
EFETIVO=$("$DIR/effective-state.sh" "$PASTA") || exit 1
if printf '%s\n' "$EFETIVO" | grep -qx 'STATE=done'; then
  echo "ERRO: $TASK já está em done (PR mergeada) — feche com faber/scripts/close-task.sh $TASK, da raiz"; exit 1
fi
if printf '%s\n' "$EFETIVO" | grep -qx 'DECLARED=pr-open'; then
  echo "→ $TASK já em pr-open (reexecução)"
else
  "$DIR/transition.sh" "$TASK" pr-open ${NO_DOCS:+--doc-sync-na "$NO_DOCS"} || exit 1
fi

PRONTA="$BRANCH @ $(git rev-parse --short HEAD)"
if [ "$TEM_REMOTO" -eq 0 ]; then
  echo "pronta (sem remoto $FABER_REMOTE): $PRONTA"
  echo "→ $FABER_OWNER_NAME: merge commit de $BRANCH em $FABER_TRUNK (G8), sem squash; depois, close-task.sh $TASK"
  echo "PR=manual"; exit 0
fi
git push -q -u "$FABER_REMOTE" "HEAD:refs/heads/$BRANCH" || { echo "ERRO: push de $BRANCH falhou"; exit 2; }
PONTA=$(git rev-parse HEAD)
REMOTA=$(git ls-remote --heads "$FABER_REMOTE" "refs/heads/$BRANCH" | cut -f1)
[ "$REMOTA" = "$PONTA" ] || { echo "ERRO: a ponta remota ($REMOTA) não é o HEAD local — não crio a PR"; exit 2; }
echo "publicada: $PRONTA"
if [ "$FABER_GH" != on ]; then
  echo "→ FABER_GH=off: $FABER_OWNER_NAME abre a PR de $BRANCH para $FABER_TRUNK (título: $TITLE; corpo: faber/tasks/$TASK/pr.md) e faz o merge commit (G8); depois, close-task.sh $TASK"
  echo "PR=manual"; exit 0
fi

URL=$(gh pr list --repo "$REPO" --head "$BRANCH" --base "$FABER_TRUNK" --state open --json url --jq '.[0].url // ""') \
  || { echo "ERRO: gh pr list falhou — pr-open já publicado; reexecute"; exit 3; }
if [ -n "$URL" ]; then
  echo "→ PR já aberta para $BRANCH (não duplico)"
else
  URL=$(gh pr create --repo "$REPO" --base "$FABER_TRUNK" --head "$BRANCH" --title "$TITLE" --body-file "$BODY") \
    || { echo "ERRO: gh pr create falhou — pr-open já publicado; reexecute"; exit 3; }
  URL=$(printf '%s\n' "$URL" | tail -1)
  [ -n "$URL" ] || { echo "ERRO: gh pr create não devolveu a URL — reexecute"; exit 3; }
  "$DIR/board.sh" comment "$N" "🏭 **$TASK**: PR aberta — $URL (merge = G8 de $FABER_OWNER_NAME; depois, /faber-approve $TASK G8)" \
    || echo "AVISO: link da PR não comentado na issue"
fi

[ "$(git rev-parse HEAD)" = "$PONTA" ] || { echo "ERRO: HEAD mudou depois da publicação — investigar"; exit 2; }
echo "PR=$URL"
