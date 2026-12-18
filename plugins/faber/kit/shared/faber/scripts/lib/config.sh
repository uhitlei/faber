#!/bin/bash
# =============================================================================
# lib/config.sh — carrega faber/config/faber.env com defaults (zero LLM).
# Use:  . "$(dirname "${BASH_SOURCE[0]}")/lib/config.sh"   (nos scripts)
# Expõe: FABER_ROOT (raiz do checkout deste script), FABER_CONFIG (path do env)
# e todas as FABER_* com defaults seguros. Nunca imprime valores de secret.
# =============================================================================
# A config vem só do faber.env desta árvore (a do script, não a do cwd) ou dos
# defaults abaixo: FABER_* que já exista é descartada e o git não é desviado para
# outro repositório ou índice. Não é defesa contra quem troca o PATH ou o shell.
for v in $(compgen -v FABER_); do
  [ "$v" = FABER_SKIP_INSTALL_CHECK ] || unset "$v" || exit 1   # readonly não sai
done
unset v GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
FABER_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)
FABER_CONFIG="$FABER_ROOT/faber/config/faber.env"
if [ -f "$FABER_CONFIG" ]; then
  FABER_INSTALLED=1
  # shellcheck source=/dev/null
  . "$FABER_CONFIG"
else
  FABER_INSTALLED=0
fi

# faber_require_install — guarda estrita. Nenhum script operacional roda numa
# arvore onde a fabrica nao foi instalada: sem faber/config/faber.env nao ha
# owner, branches nem comandos de validacao, e cair em defaults produziria
# gates aprovados contra a configuracao errada. Falha ruidosa, nunca silenciosa.
# FABER_SKIP_INSTALL_CHECK=1 libera (usado pelas suites em sandbox).
faber_require_install() {
  [ "${FABER_SKIP_INSTALL_CHECK:-0}" = "1" ] && return 0
  [ "$FABER_INSTALLED" = "1" ] && return 0
  echo "ERRO: Faber nao esta instalado nesta arvore." >&2
  echo "      esperado: $FABER_CONFIG" >&2
  echo "      instale com:  /faber:install   (plugin do Claude Code)" >&2
  echo "                ou:  bash install.sh $FABER_ROOT" >&2
  exit 1
}
: "${FABER_PROJECT:=Projeto}"
: "${FABER_OWNER:=owner}"
: "${FABER_OWNER_NAME:=Owner}"
: "${FABER_LANG:=pt-BR}"
: "${FABER_REMOTE:=origin}"
: "${FABER_TRUNK:=develop}"
: "${FABER_MAIN:=main}"
: "${FABER_WORKTREES:=on}"
: "${FABER_INTERACTION:=gates}"
: "${FABER_BYPASS:=on}"
: "${FABER_GH:=on}"
: "${FABER_GH_REPO:=}"
: "${FABER_BOARD:=off}"
: "${FABER_GH_PROJECT_TITLE:=}"
: "${FABER_SPECS_DIR:=specs}"
: "${FABER_CMD_LINT:=npm run lint}"
: "${FABER_CMD_BUILD:=npm run build}"
: "${FABER_CMD_TEST:=npm run test}"
: "${FABER_CMD_SMOKE:=}"
: "${FABER_E2E:=off}"
: "${FABER_CMD_E2E:=npx playwright test}"
: "${FABER_E2E_CMD_REGEX:=playwright\S*\s+test\b}"
: "${FABER_E2E_SUMMARY_REGEX:=\d+\s+passed\b}"
: "${FABER_E2E_FAIL_REGEX:=\d+\s+failed\b}"
: "${FABER_MIGRATIONS_DIR:=}"
: "${FABER_MIGRATION_CHECKS:=}"
: "${FABER_PROTECTED_PATHS:=}"
: "${FABER_SECRET_FILES:=.env,.env.local}"
: "${FABER_FAST_MAX_FILES:=3}"
: "${FABER_FAST_MAX_LINES:=100}"
: "${FABER_FAST_DENY_PATHS:=*auth*,*autentic*,*login*,*password*,*senha*,*credencia*,*crypt*,*permiss*,*payment*,*pagament*,*billing*,*cobran*,api/,routes/,*.sql,*.proto,*.graphql,openapi*,swagger*,Dockerfile*,docker-compose*,*.tf,infra/,deploy/,terraform/,k8s/,helm/,*secur*,*session*,*jwt*,*csrf*,*secret*,*token*,*cors*,routes.*,controllers/,*.d.ts,.gitlab-ci*,jenkinsfile,.circleci/,azure-pipelines*,bitbucket-pipelines*,.travis.yml,vercel.json,netlify.toml,serverless*}"
: "${FABER_REFS_DENY:=}"
: "${FABER_REFS_CONFIRM:=}"
: "${FABER_CMDS_DENY:=}"
: "${FABER_CMDS_CONFIRM:=}"
: "${FABER_SONAR:=off}"
: "${FABER_SONAR_PROJECT_KEY:=}"
: "${FABER_LOCAL_ENV:=off}"
: "${FABER_DESIGN_SYSTEM:=off}"
: "${FABER_DASHBOARD:=off}"
: "${FABER_GUARDS_BLOCK:=}"

# owner/repo do GitHub: config > remote
faber_gh_repo() {
  if [ -n "$FABER_GH_REPO" ]; then echo "$FABER_GH_REPO"; return; fi
  local url
  url=$(git -C "$FABER_ROOT" remote get-url "$FABER_REMOTE" 2>/dev/null) || return 1
  url="${url%.git}"
  case "$url" in
    git@*:*)   echo "${url#*:}" ;;
    http*://*) echo "$url" | sed -E 's#^https?://[^/]+/##' ;;
    *) return 1 ;;
  esac
}

# faber_trunk_ref <dir> — ref completa do trunk: a de rastreio do remoto; sem ela
# (repositório sem remoto, FABER_GH=off), a branch local. Vazio = não há trunk.
faber_trunk_ref() {
  local r
  for r in "refs/remotes/$FABER_REMOTE/$FABER_TRUNK" "refs/heads/$FABER_TRUNK"; do
    git -C "$1" show-ref --verify --quiet "$r" && { echo "$r"; return 0; }
  done
  return 0
}

# faber_tree <dir> — árvore git do checkout como está no disco (com os não
# rastreados, sem faber/tasks/ nem .claude/worktrees/), num índice temporário:
# o índice real não muda. Liga a evidência à versão do código; commit do
# state.yaml ou log novo não a muda.
faber_tree() {
  local d t top
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  d=$(mktemp -d) || return 1
  t=$(unset GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT   # um filtro vindo do ambiente mudaria a árvore lida
    cd "$top" \
      && { cp "$(git rev-parse --git-path index)" "$d/i" 2>/dev/null; :; } \
      && GIT_INDEX_FILE="$d/i" git add -A . 2>/dev/null \
      && GIT_INDEX_FILE="$d/i" git rm -r -q --cached --ignore-unmatch -- faber/tasks .claude/worktrees >/dev/null 2>&1 \
      && GIT_INDEX_FILE="$d/i" git write-tree 2>/dev/null)
  rm -rf "$d"; [ -n "$t" ] && echo "$t"
}

# faber_base <dir> — de onde a demanda saiu: merge-base de HEAD com
# <remote>/<trunk> e <trunk> (os que existirem), como o lane.sh mede.
faber_base() {
  local b bs=""
  for b in "$FABER_REMOTE/$FABER_TRUNK" "$FABER_TRUNK"; do
    git -C "$1" rev-parse -q --verify "$b^{commit}" >/dev/null 2>&1 && bs="$bs $b"
  done
  # shellcheck disable=SC2086
  [ -n "$bs" ] && git -C "$1" merge-base HEAD $bs 2>/dev/null
}
