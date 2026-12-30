#!/bin/bash
# =============================================================================
# close-task.sh — fecha a demanda depois do merge da PR (zero LLM, NÃO commita).
# ARQUITETURA §6.3/§18-G8/G9. G8/G9 vão para a issue; o state.yaml do trunk fica
# em pr-open (done derivado).
#
# Fase 1 — conferência (qualquer falha = nada alterado):
#   1. fetch com poda (sem rede → exit 3);
#   2. PRs de feature/TASK-N: alguma aberta → exit 2; senão a MERGED mais
#      recente, do próprio repo, com base <trunk> e merge commit dentro do trunk;
#      nenhuma → exit 2;
#   3. effective-state.sh: done derivado (trunk em pr-open); senão exit 2 com a
#      receita de reconciliar;
#   4. worktree.sh clean --check (branch inteira no trunk, worktree limpo, sem
#      checkout fora do caminho padrão);
#   5. issue legível (gh issue view).
# Fase 2 — efeitos, cada um idempotente: smoke pós-merge (FABER_CMD_SMOKE; vazio =
#   desligado; vermelho só avisa, o código já está no trunk) e comentário G8/G9 com
#   o resultado dele (marcador oculto: nenhum dos dois se repete) · fecha a issue ·
#   board.sh move N done (falha = aviso) · worktree.sh clean (por último: remove o
#   checkout e a branch).
# FABER_GH=off: sem PR nem issue a conferir. Vale 1 (pulado sem remoto), 3 e 4 — o
#   pr-open no trunk e a branch inteira nele provam o merge — e a fase 2 é smoke e
#   clean; G8/G9 saem só no terminal (o registro é o merge commit do Owner).
# Nunca faz merge, push ao trunk nem commit.
#
# Uso (da raiz): faber/scripts/close-task.sh <TASK-XXX>
# Exit: 0 fechada (ou já estava) · 1 uso ou cwd dentro do worktree que sai ·
#       2 pré-condição não atendida, nada alterado · 3 sem rede/gh, reexecute ·
#       4 parcial (GitHub feito, faxina local falhou) — reexecute.
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install

[ $# -eq 1 ] || { echo "uso: close-task.sh <TASK-XXX>"; exit 1; }
N="${1#TASK-}"
case "$N" in ''|*[!0-9]*) echo "uso: close-task.sh <TASK-XXX>"; exit 1 ;; esac
TASK="TASK-$N"; BRANCH="feature/$TASK"
REPO=""; TEM_REMOTO=1
[ "$FABER_GH" = on ] || git -C "$FABER_ROOT" remote get-url "$FABER_REMOTE" >/dev/null 2>&1 || TEM_REMOTO=0
[ "$FABER_GH" != on ] || REPO=$(faber_gh_repo) || { echo "ERRO: não descobri owner/repo (defina FABER_GH_REPO)"; exit 1; }

GIT_COMMON=$(git rev-parse --git-common-dir 2>/dev/null) || { echo "ERRO: fora de um repositório git"; exit 1; }
WT="$(cd "$(dirname "$GIT_COMMON")" && pwd -P)/.claude/worktrees/$TASK"
case "$(pwd -P)/" in ("$WT"/*) echo "ERRO: o diretório corrente está dentro do worktree que vai ser removido — rode da raiz"; exit 1 ;; esac
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT

# ── Fase 1: conferência ─────────────────────────────────────────────────────
[ "$TEM_REMOTO" -eq 0 ] || git fetch -q -p "$FABER_REMOTE" || { echo "NÃO EXECUTADO: fetch de $FABER_REMOTE falhou (sem rede?) — nada alterado"; exit 3; }

TRUNK_REF=$(faber_trunk_ref "$FABER_ROOT")

if [ "$FABER_GH" = on ]; then
PR_JSON=$(gh pr list --repo "$REPO" --head "$BRANCH" --state all \
            --json number,state,url,mergedAt,mergedBy,mergeCommit,baseRefName,isCrossRepository) \
  || { echo "NÃO EXECUTADO: gh pr list falhou (sem rede ou gh sem login) — nada alterado"; exit 3; }
PR_INFO=$(printf '%s' "$PR_JSON" | python3 -c '
import json, subprocess, sys
trunk_ref, trunk = sys.argv[1], sys.argv[2]
prs = json.load(sys.stdin)
abertas = ["#%s" % p.get("number") for p in prs if p.get("state") == "OPEN"]
if abertas:
    print("OPEN\t" + " ".join(abertas)); sys.exit(0)
def no_trunk(p):
    oid = (p.get("mergeCommit") or {}).get("oid") or ""
    return oid and subprocess.run(["git", "merge-base", "--is-ancestor", oid, trunk_ref],
                                  capture_output=True).returncode == 0
ok = [p for p in prs if p.get("state") == "MERGED" and p.get("baseRefName") == trunk
      and not p.get("isCrossRepository") and no_trunk(p)]
if not ok:
    print("NONE"); sys.exit(0)
p = max(ok, key=lambda p: p.get("mergedAt") or "")
print("\t".join(["MERGED", str(p.get("number")), p.get("url") or "?",
                 (p.get("mergedBy") or {}).get("login") or "?", p.get("mergedAt") or "?",
                 p["mergeCommit"]["oid"]]))
' "$TRUNK_REF" "$FABER_TRUNK") && [ -n "$PR_INFO" ] \
  || { echo "NÃO EXECUTADO: resposta do gh pr list ilegível — nada alterado"; exit 3; }
IFS=$'\t' read -r PR_KIND PR_NUM PR_URL PR_BY PR_AT PR_OID <<< "$PR_INFO"

case "$PR_KIND" in
  OPEN) echo "RECUSADO: PR $PR_NUM de $BRANCH ainda aberta — o merge é de $FABER_OWNER_NAME (G8). Nada alterado."; exit 2 ;;
  NONE) echo "RECUSADO: nenhuma PR de $BRANCH mergeada em $FABER_TRUNK (merge commit no trunk). Nada alterado."; exit 2 ;;
esac
MERGEADA="a PR #$PR_NUM foi mergeada"
else
  MERGEADA="sem merge de $BRANCH em $FABER_TRUNK, ou ele veio sem o registro de pr-open"
fi

if ! "$DIR/effective-state.sh" "$TASK" 2>/dev/null | grep -qx 'DERIVED=yes'; then
  echo "RECUSADO: a cópia do trunk não está em pr-open, sem done derivado ($MERGEADA)."
  echo "Reconciliar, se o merge já aconteceu sem o registro de pr-open:"
  echo "  1. faber/scripts/worktree.sh open $TASK (integra o trunk);"
  echo "  2. siga o /faber-pr até o open-pr.sh $TASK (registra pr-open e abre a PR);"
  echo "  3. depois do merge dessa PR (G8), rode close-task.sh de novo. Nada alterado."
  exit 2
fi

LIMPA=$("$DIR/worktree.sh" clean "$TASK" --check 2>&1) \
  || { echo "RECUSADO: a faxina não pode rodar — nada alterado:"; printf '%s\n' "$LIMPA" | sed 's/^/  /'; exit 2; }

smoke() {  # → SMOKE: vazio (desligado) ou "ok"/"FALHOU (exit N)"; o log não fica: nada se commita depois do merge
  SMOKE=""; [ -n "$FABER_CMD_SMOKE" ] || return 0
  mkdir -p "$TMP/smoke"
  local out rc
  out=$("$DIR/evidence.sh" "$TMP/smoke" smoke -- bash -c "$FABER_CMD_SMOKE" 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then SMOKE="ok"; echo "smoke: ok"; return 0; fi
  SMOKE="FALHOU (exit $rc)"; echo "smoke: $SMOKE"; printf '%s\n' "$out" | tail -n +2
  echo "AVISO: o smoke falhou depois do merge — a demanda fecha assim mesmo; avise $FABER_OWNER_NAME e proponha /faber-bug vinculado a $TASK."
}

if [ "$FABER_GH" != on ]; then
  smoke
  MERGE_OID=$(git log --first-parent --format=%h -1 "$TRUNK_REF" -- "faber/tasks/$TASK/state.yaml")
  echo "G8: $BRANCH no trunk ($MERGE_OID) · G9: done derivado — FABER_GH=off, sem issue a comentar"
  "$DIR/worktree.sh" clean "$TASK" || { echo "PARCIAL: faxina local falhou (worktree.sh clean $TASK) — reexecute"; exit 4; }
  echo "OK: $TASK fechada (done derivado) — nenhum commit criado"
  exit 0
fi

ISSUE_JSON=$(gh issue view "$N" --repo "$REPO" --json state,comments) \
  || { echo "NÃO EXECUTADO: gh issue view $N falhou — nada alterado"; exit 3; }
MARCA="<!-- faber:close:$TASK -->"
read -r ISSUE_STATE TEM_MARCA <<< "$(printf '%s' "$ISSUE_JSON" | python3 -c '
import json, sys
d = json.load(sys.stdin)
tem = any(sys.argv[1] in (c.get("body") or "") for c in d.get("comments") or [])
print(d.get("state") or "?", "yes" if tem else "no")' "$MARCA")"
[ -n "${TEM_MARCA:-}" ] || { echo "NÃO EXECUTADO: resposta do gh issue view ilegível — nada alterado"; exit 3; }

# ── Fase 2: efeitos (idempotentes) ──────────────────────────────────────────
if [ "$TEM_MARCA" != yes ]; then
  smoke
  DOC=$(git show "$TRUNK_REF:faber/tasks/$TASK/state.yaml" | python3 -c '
import sys, yaml
d = yaml.safe_load(sys.stdin) or {}
ds = d.get("doc_sync") if isinstance(d.get("doc_sync"), dict) else {}
if ds.get("status") == "not-applicable":
    print("não aplicável — " + " ".join(str(ds.get("reason") or "").split()).replace("@", "@\u200b"))
else:
    print("consolidada nas specs na própria PR (handoff do doc-writer)")')
  # o login do gh é o da pessoa: quem diz que foi o contrato é o merge commit do merge-pr.sh
  CONTRATO=$(git log -1 --format=%B "$PR_OID" | sed -n 's/^Faber-Contract: *\([0-9a-f]*\)$/\1/p')
  POR="por \`$PR_BY\`"
  [ -z "$CONTRATO" ] || POR="por contrato (\`${CONTRATO:0:12}\`, modo autônomo; volta: tag \`faber/before-$TASK\`)"
  cat > "$TMP/close.md" <<EOF
$MARCA
🏭 **$TASK — fechada** (\`close-task.sh\`, $(date +%Y-%m-%dT%H:%M:%S%z))

- **G8 · merge:** PR #$PR_NUM mergeada $POR em $PR_AT (commit \`${PR_OID:0:12}\`) — $PR_URL
- **G9 · done:** documentação $DOC${SMOKE:+
- **Smoke pós-merge:** $SMOKE}
- Estado efetivo: \`done\` (derivado — o \`state.yaml\` do trunk fica em \`pr-open\`; G8/G9 constam aqui).
EOF
  gh issue comment "$N" --repo "$REPO" --body-file "$TMP/close.md" >/dev/null \
    || { echo "NÃO EXECUTADO: comentário de fechamento falhou — reexecute (nada local foi alterado)"; exit 3; }
  echo "issue #$N: comentário G8/G9 publicado"
fi
if [ "$ISSUE_STATE" != CLOSED ]; then
  gh issue close "$N" --repo "$REPO" --reason completed >/dev/null \
    || { echo "NÃO EXECUTADO: gh issue close $N falhou — reexecute"; exit 3; }
  echo "issue #$N: fechada"
fi
"$DIR/board.sh" move "$N" "done" || echo "AVISO: board não movido (board.sh move $N done)"
"$DIR/worktree.sh" clean "$TASK" || { echo "PARCIAL: GitHub feito, faxina local falhou (worktree.sh clean $TASK) — reexecute"; exit 4; }
echo "OK: $TASK fechada (done derivado) — nenhum commit criado"
