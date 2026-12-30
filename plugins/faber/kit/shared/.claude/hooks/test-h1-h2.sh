#!/bin/bash
# test-h1-h2.sh — Evidência executável dos hooks H1/H2 do kit.
# Cria um repo-sandbox descartável COM faber/config/faber.env próprio
# (owner=owner, trunk=develop, refs proibidos/confirmar, paths protegidos,
# migrations em db/migrations) e compara a decisão (deny/ask/allow/pass) com
# o esperado. Uso:
#   bash test-h1-h2.sh [/caminho/para/.claude/hooks]
set -u
HOOKS_DIR="${1:-$(cd "$(dirname "$0")" && pwd)}"
H1="$HOOKS_DIR/h1-bash-guard.sh"
H2="$HOOKS_DIR/h2-write-guard.sh"
[ -f "$H1" ] && [ -f "$H2" ] && [ -f "$HOOKS_DIR/faber_config.py" ] || { echo "hooks/faber_config.py não encontrados em $HOOKS_DIR"; exit 1; }

SB=$(mktemp -d)
trap 'rm -rf "$SB"' EXIT
git -C "$SB" init -q -b "feature/TASK-999"
git -C "$SB" config user.email t@t && git -C "$SB" config user.name t
mkdir -p "$SB/db/migrations" "$SB/src/generated" "$SB/.github/workflows" "$SB/faber/config"
cat > "$SB/faber/config/faber.env" <<'EOF'
FABER_OWNER="owner"
FABER_OWNER_NAME="Owner"
FABER_TRUNK="develop"
FABER_MAIN="main"
FABER_REMOTE="origin"
FABER_MIGRATIONS_DIR="db/migrations"
FABER_PROTECTED_PATHS="src/generated/,schema.prisma"
FABER_SECRET_FILES=".env,.env.local,.env.admin"
FABER_REFS_DENY="prod-ref-abc123"
FABER_REFS_CONFIRM="hml-ref-xyz789"
FABER_CMDS_CONFIRM="\bdb\s+push\b ;; \bdocker\s+push\b"
FABER_CMDS_DENY="\bterraform\s+destroy\b"
EOF
echo "-- antiga" > "$SB/db/migrations/20250101000000_antiga.sql"
git -C "$SB" add -A && git -C "$SB" commit -qm "base"
echo "-- nova, só na feature (não versionada ainda)" > "$SB/db/migrations/20260720120000_nova.sql"

PASS=0; FAIL=0
res() {  # res <h1|h2> <json> → deny|ask|allow|warn (AVISO sem decisão)|pass
  local hook="$1" json="$2" out dec file
  case "$hook" in h1) file="$H1" ;; h2) file="$H2" ;; -) printf '%s' "$json"; return ;; *) file="$hook" ;; esac
  out=$(printf '%s' "$json" | bash "$file" 2>/dev/null)
  dec=$(printf '%s' "$out" | python3 -c 'import sys,json
try:
    h = json.load(sys.stdin)["hookSpecificOutput"]
    print(h.get("permissionDecision") or ("warn" if "AVISO" in h.get("additionalContext", "") else "pass"))
except Exception: print("pass")' 2>/dev/null)
  printf '%s' "${dec:-pass}"
}
caso() {  # caso <nome> <esperado> <h1|h2|-> <json> (com -, o próprio valor)
  local nome="$1" esperado="$2" hook="$3" json="$4" got
  got=$(res "$hook" "$json")
  if [ "$got" = "$esperado" ]; then PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-58s esperado=%-5s obtido=%s\n' "$st" "$nome" "$esperado" "$got"
}
# MODO = permission_mode da sessão no JSON do hook (vazio = campo ausente)
MODO=""
jbash() { python3 -c 'import json,sys; d={"tool_name":"Bash","tool_input":{"command":sys.argv[1]},"cwd":sys.argv[2]}; sys.argv[3] and d.update(permission_mode=sys.argv[3]); print(json.dumps(d))' "$1" "$SB" "$MODO"; }
jedit() { python3 -c 'import json,sys; d={"tool_name":"Edit","tool_input":{"file_path":sys.argv[1]},"cwd":sys.argv[2]}; sys.argv[3] and d.update(permission_mode=sys.argv[3]); print(json.dumps(d))' "$1" "$SB" "$MODO"; }

echo "== H1 — deny =="
caso "token PROIBIDO (ref de PROD) em qualquer comando" deny h1 "$(jbash 'algum-cli db push --project-ref prod-ref-abc123')"
caso "regex PROIBIDA (terraform destroy)"        deny h1 "$(jbash 'terraform destroy -auto-approve')"
caso "push para o trunk (develop)"               deny h1 "$(jbash 'git push origin develop')"
caso "push HEAD:refs/heads/main"                 deny h1 "$(jbash 'git push origin HEAD:refs/heads/main')"
caso "gh pr merge 12"                            deny h1 "$(jbash 'gh pr merge 12 --squash')"
caso "gh api PUT pulls/5/merge"                  deny h1 "$(jbash 'gh api -X PUT repos/o/r/pulls/5/merge')"
caso "gh api POST implicito (campos) /merges"    deny h1 "$(jbash 'gh api repos/o/r/merges -f base=main -f head=feature/x')"
caso "gh api DELETE refs/heads/develop"          deny h1 "$(jbash 'gh api -X DELETE repos/o/r/git/refs/heads/develop')"
caso "gh api graphql mergePullRequest"           deny h1 "$(jbash "gh api graphql -f query='mutation { mergePullRequest(input:{}) }'")"

echo "== H1 — ask =="
caso "token de CONFIRMAR (ref de HML)"           ask  h1 "$(jbash 'algum-cli db push --project-ref hml-ref-xyz789')"
caso "regex de CONFIRMAR (db push sem ref)"      ask  h1 "$(jbash 'algum-cli db push')"
caso "regex de CONFIRMAR (docker push)"          ask  h1 "$(jbash 'docker push minha-imagem:latest')"
caso "sed -i em workflow (bypass H2)"            ask  h1 "$(jbash 'sed -i s/a/b/ .github/workflows/ci.yml')"
caso "redirecionamento para path protegido"      ask  h1 "$(jbash 'echo x > src/generated/types.ts')"
caso "redirecionamento para migration"           ask  h1 "$(jbash 'echo x > db/migrations/1_x.sql')"
caso "tee em faber.env (config da fábrica)"    ask  h1 "$(jbash 'echo FABER_OWNER=eu | tee faber/config/faber.env')"

echo "== H1 — pass (não pode atrapalhar o trabalho legítimo) =="
caso "push da feature branch"                    pass h1 "$(jbash 'git push -u origin feature/TASK-999')"
caso "commit na feature branch"                  pass h1 "$(jbash 'git commit -m \"feat: x\"')"
caso "merge do trunk NA feature (update)"        pass h1 "$(jbash 'git merge develop')"
caso "checkout de feature/main-menu"             pass h1 "$(jbash 'git checkout feature/main-menu')"
caso "gh api graphql board (ProjectV2)"          pass h1 "$(jbash "gh api graphql -f query='mutation { updateProjectV2ItemFieldValue(input:{}) }'")"
caso "gh api GET pulls/5"                        pass h1 "$(jbash 'gh api repos/o/r/pulls/5')"
caso "docker compose up (local)"                 pass h1 "$(jbash 'docker compose up -d')"
caso "grep em workflow (leitura, sem redir)"     pass h1 "$(jbash 'grep -n on: .github/workflows/ci.yml')"
caso "grep em hooks com 2>/dev/null (leitura)"   pass h1 "$(jbash 'grep -rn H1 .claude/hooks/ 2>/dev/null')"
caso "cat de .env.example com 2>&1 (leitura)"   pass h1 "$(jbash 'cat .env.example 2>&1 | head')"
caso "redir real mesmo com 2>/dev/null junto"    ask  h1 "$(jbash 'echo x > .env 2>/dev/null')"
# Guarda de um projeto só vem do faber.env dele (sem regra embutida no hook).
caso "owner:passkey sem regra no faber.env"      pass h1 "$(jbash 'npm run owner:passkey add')"
caso "Edit em owner-passkeys.json sem regra"     pass h2 "$(jedit '/Users/x/.app/owner-passkeys.json')"

echo "== H1 — gates humanos via gate-set =="
caso "gate-set G1 approved -> ask (aprovacao=Owner)"  ask  h1 "$(jbash 'faber/scripts/gate-set.sh TASK-74 G1 approved --by owner')"
caso "gate-set G6 approved (com bash na frente)"      ask  h1 "$(jbash 'bash faber/scripts/gate-set.sh TASK-74 G6 approved --by owner')"
caso "gate-set G2 approved por cto (gate do CTO)"     pass h1 "$(jbash 'faber/scripts/gate-set.sh TASK-74 G2 approved --by cto')"
caso "gate-set G1 pending (nao e aprovacao)"         pass h1 "$(jbash 'faber/scripts/gate-set.sh TASK-74 G1 pending --by cto')"
caso "workflow-unlock -> ask (decisao do Owner)"     ask  h1 "$(jbash 'faber/scripts/workflow-unlock.sh TASK-74 --by owner')"
caso "workflow-unlock --revoke (restringe) livre"    pass h1 "$(jbash 'faber/scripts/workflow-unlock.sh TASK-74 --by owner --revoke')"

echo "== H2 =="
caso "Edit em path protegido (prefixo src/generated/)" deny h2 "$(jedit 'src/generated/types.ts')"
caso "Edit em path protegido (arquivo schema.prisma)"  deny h2 "$(jedit 'schema.prisma')"
caso "Edit em .env.local"                        deny h2 "$(jedit '.env.local')"
caso "Edit em .env"                              deny h2 "$(jedit '.env')"
caso "Edit fora do repo em arquivo protegido por nome" deny h2 "$(jedit '/Users/x/outro/schema.prisma')"
# Todo deny manda não contornar ("N\u00e3o contorne" no JSON); ask não (é o Owner quem decide).
for par in "h1|$(jbash 'git push origin develop')|deny" "h2|$(jedit '.env')|deny" \
           "h1|$(jbash 'faber/scripts/workflow-unlock.sh TASK-74 --by owner')|ask"; do
  hk=${par%%|*}; js=${par#*|}; js=${js%|*}; ev=${par##*|}
  if [ "$hk" = h1 ]; then f="$H1"; else f="$H2"; fi
  printf '%s' "$js" | bash "$f" 2>/dev/null | grep -q 'contorne por outro caminho' && tem=sim || tem=nao
  if { [ "$ev" = deny ] && [ $tem = sim ]; } || { [ "$ev" = ask ] && [ $tem = nao ]; }; then
    PASS=$((PASS+1)); echo "OK     $hk $ev: 'Não contorne' só no deny"
  else FAIL=$((FAIL+1)); echo "FALHOU $hk $ev: 'Não contorne' só no deny"; fi
done
caso "Edit em .env.admin (configurado)"          deny h2 "$(jedit '.env.admin')"
caso "Edit em workflow (sem unlock -> ask)"      ask  h2 "$(jedit '.github/workflows/ci.yml')"
caso "migration já no histórico"                 deny h2 "$(jedit 'db/migrations/20250101000000_antiga.sql')"
caso "colisão de timestamp com o histórico"      deny h2 "$(jedit 'db/migrations/20250101000000_outra.sql')"
caso "migration nova da feature (editável)"      pass h2 "$(jedit 'db/migrations/20260720120000_nova.sql')"
caso "arquivo comum de src (editável)"           pass h2 "$(jedit 'src/App.tsx')"
caso "Edit em faber.env -> ask"                ask  h2 "$(jedit 'faber/config/faber.env')"

echo "== H2 — workflow auto-unlock via state.yaml =="
DEM="$SB/faber/tasks/TASK-999"; mkdir -p "$DEM"
wu() { printf 'task: TASK-999\nworkflow_unlock:\n  authorized: %s\n  by: %s\n' "$1" "$2" > "$DEM/state.yaml"; }
rm -f "$DEM/state.yaml"
caso "workflow sem state.yaml -> ask"                  ask   h2 "$(jedit '.github/workflows/ci.yml')"
wu true owner;  caso "workflow_unlock pelo owner -> allow"      allow h2 "$(jedit '.github/workflows/ci.yml')"
wu true cto;    caso "workflow_unlock por cto (ignora) -> ask"  ask   h2 "$(jedit '.github/workflows/ci.yml')"
wu false owner; caso "workflow_unlock authorized:false -> ask"  ask   h2 "$(jedit '.github/workflows/ci.yml')"
rm -f "$DEM/state.yaml"

echo "== H2 — guarda-vidas da fábrica =="
caso "Edit em .claude/settings.json -> ask"           ask  h2 "$(jedit '.claude/settings.json')"
caso "Edit em .claude/hooks/h1-bash-guard.sh -> ask"  ask  h2 "$(jedit '.claude/hooks/h1-bash-guard.sh')"
caso "Edit em .claude/commands/faber-task.md (livre)"    pass h2 "$(jedit '.claude/commands/faber-task.md')"

echo "== Modo bypass (permission_mode=bypassPermissions, FABER_BYPASS=on) =="
MODO="bypassPermissions"
caso "bypass: token de CONFIRMAR passa livre"         pass  h1 "$(jbash 'algum-cli db push --project-ref hml-ref-xyz789')"
caso "bypass: regex de CONFIRMAR (docker push) livre" pass  h1 "$(jbash 'docker push minha-imagem:latest')"
caso "bypass: comando comum segue livre"              pass  h1 "$(jbash 'npm run test')"
caso "bypass: token PROIBIDO segue deny"              deny  h1 "$(jbash 'algum-cli db push --project-ref prod-ref-abc123')"
caso "bypass: regex PROIBIDA segue deny"              deny  h1 "$(jbash 'terraform destroy -auto-approve')"
caso "bypass: push para o trunk segue deny"           deny  h1 "$(jbash 'git push origin develop')"
caso "bypass: gh pr merge segue deny"                 deny  h1 "$(jbash 'gh pr merge 12 --squash')"
caso "bypass: gate-set G1 approved SEGUE ask (humano)" ask  h1 "$(jbash 'faber/scripts/gate-set.sh TASK-74 G1 approved --by owner')"
caso "bypass: gate-set G8 approved SEGUE ask (humano)" ask  h1 "$(jbash 'bash faber/scripts/gate-set.sh TASK-74 G8 approved --by owner')"
caso "bypass: workflow-unlock SEGUE ask (humano)"    ask   h1 "$(jbash 'bash faber/scripts/workflow-unlock.sh TASK-74 --by owner')"
caso "bypass: gate-set G2 do CTO livre"               pass  h1 "$(jbash 'faber/scripts/gate-set.sh TASK-74 G2 approved --by cto')"
caso "bypass: sed -i em workflow -> deny (não ask)"   deny  h1 "$(jbash 'sed -i s/a/b/ .github/workflows/ci.yml')"
caso "bypass: tee em faber.env -> deny"               deny  h1 "$(jbash 'echo FABER_OWNER=eu | tee faber/config/faber.env')"
caso "bypass: redir em path protegido -> deny"        deny  h1 "$(jbash 'echo x > src/generated/types.ts')"
caso "bypass: grep em hooks com 2>/dev/null livre"    pass  h1 "$(jbash 'grep -rn H1 .claude/hooks/ 2>/dev/null')"
caso "bypass: Edit em .env segue deny"                deny  h2 "$(jedit '.env')"
caso "bypass: Edit em path protegido segue deny"      deny  h2 "$(jedit 'src/generated/types.ts')"
caso "bypass: migration no histórico segue deny"      deny  h2 "$(jedit 'db/migrations/20250101000000_antiga.sql')"
caso "bypass: migration nova livre"                   pass  h2 "$(jedit 'db/migrations/20260720120000_nova.sql')"
caso "bypass: arquivo comum livre"                    pass  h2 "$(jedit 'src/App.tsx')"
caso "bypass: Edit em .claude/settings.json -> deny"  deny  h2 "$(jedit '.claude/settings.json')"
caso "bypass: Edit em hook -> deny"                   deny  h2 "$(jedit '.claude/hooks/h1-bash-guard.sh')"
caso "bypass: Edit em faber.env -> deny"              deny  h2 "$(jedit 'faber/config/faber.env')"
caso "bypass: workflow sem unlock -> deny"            deny  h2 "$(jedit '.github/workflows/ci.yml')"
wu true owner
caso "bypass: workflow com unlock do owner -> allow"  allow h2 "$(jedit '.github/workflows/ci.yml')"
rm -f "$DEM/state.yaml"

echo "== Modo bypass — só vale para bypassPermissions e com FABER_BYPASS=on =="
MODO="acceptEdits"
caso "acceptEdits: docker push segue ask"             ask   h1 "$(jbash 'docker push minha-imagem:latest')"
caso "acceptEdits: Edit em settings.json segue ask"   ask   h2 "$(jedit '.claude/settings.json')"
MODO="default"
caso "default: token de CONFIRMAR segue ask"          ask   h1 "$(jbash 'algum-cli db push --project-ref hml-ref-xyz789')"
MODO="bypassPermissions"
echo 'FABER_BYPASS="off"' >> "$SB/faber/config/faber.env"
caso "FABER_BYPASS=off: docker push segue ask"        ask   h1 "$(jbash 'docker push minha-imagem:latest')"
caso "FABER_BYPASS=off: workflow sem unlock -> ask"   ask   h2 "$(jedit '.github/workflows/ci.yml')"
caso "FABER_BYPASS=off: sed -i em workflow -> ask"    ask   h1 "$(jbash 'sed -i s/a/b/ .github/workflows/ci.yml')"
MODO=""
echo 'FABER_BYPASS="on"' >> "$SB/faber/config/faber.env"

echo "== H1 por argumentos — git/gh (deny) =="
caso "push --all"                                     deny h1 "$(jbash 'git push --all')"
caso "push --mirror"                                  deny h1 "$(jbash 'git push --mirror origin')"
caso "push --mirr (abreviado, o git aceita)"          deny h1 "$(jbash 'git push --mirr')"
caso "push refs/heads/* (todas as branches)"          deny h1 "$(jbash "git push origin 'refs/heads/*:refs/heads/*'")"
caso "push origin ma\"in\" (aspas no meio)"           deny h1 "$(jbash 'git push origin ma"in"')"
caso "git -C . push origin main"                      deny h1 "$(jbash 'git -C . push origin main')"
caso "gh api -XPUT pulls/1/merge (colado)"            deny h1 "$(jbash 'gh api -XPUT repos/a/b/pulls/1/merge')"
caso "gh api --method PUT pulls/1/merge"              deny h1 "$(jbash 'gh api --method PUT repos/a/b/pulls/1/merge')"
caso "gh pr \\+quebra de linha+merge 1"               deny h1 "$(jbash $'gh pr \\\nmerge 1')"
caso "bash -c 'git push --all'"                       deny h1 "$(jbash "bash -c 'git push --all'")"
caso "eval gh api -XPUT .../merge"                    deny h1 "$(jbash 'eval "gh api -XPUT repos/a/b/pulls/1/merge"')"
caso "\$(git push --mirror) em atribuição"            deny h1 "$(jbash 'x=$(git push --mirror)')"
caso "{ git push --all; } (grupo)"                    deny h1 "$(jbash '{ git push --all; }')"
caso "sudo git -c k=v push --all"                     deny h1 "$(jbash 'sudo git -c core.x=1 push --all')"

echo "== H1 — state.yaml pelo shell (deny em qualquer modo) =="
ST=faber/tasks/TASK-1/state.yaml
caso "sed -i em state.yaml"                           deny h1 "$(jbash "sed -i s/pending/approved/ $ST")"
caso "redirecionamento >> para state.yaml"            deny h1 "$(jbash "echo 'approver: owner' >> $ST")"
caso "tee em state.yaml"                              deny h1 "$(jbash "cat /tmp/s | tee $ST")"
caso "cp por cima do state.yaml"                      deny h1 "$(jbash "cp /tmp/s.yaml $ST")"
caso "python3 abrindo state.yaml"                     deny h1 "$(jbash "python3 -c \"open('$ST','w')\"")"
caso "sed -i em lane do state.yaml"                   deny h1 "$(jbash "sed -i '' 's/lane: full/lane: fast/' $ST")"
caso "python3 -c grava lane_size no state.yaml"       deny h1 "$(jbash "python3 -c \"import yaml;p='$ST';d=yaml.safe_load(open(p));d['lane_size']=None;yaml.safe_dump(d,open(p,'w'))\"")"
caso "yq -i em state.yaml"                            deny h1 "$(jbash "yq -i '.state = \"done\"' $ST")"
caso "perl -pi em state.yaml"                         deny h1 "$(jbash "perl -pi -e s/a/b/ $ST")"
caso "git show redirecionado para state.yaml"         deny h1 "$(jbash "git show HEAD:$ST > $ST")"
caso "find -name state.yaml -delete"                  deny h1 "$(jbash 'find faber/tasks -name state.yaml -delete')"
caso "bash -c com sed -i em state.yaml"               deny h1 "$(jbash "bash -c 'sed -i s/a/b/ $ST'")"
MODO="bypassPermissions"
caso "bypass: sed -i em state.yaml"                   deny h1 "$(jbash "sed -i s/pending/approved/ $ST")"
MODO=""
caso "cat do state.yaml (leitura)"                    pass h1 "$(jbash "cat $ST")"
caso "grep/sed -n/head/tail/yq no state.yaml"         pass h1 "$(jbash "grep -n state $ST; sed -n 1,9p $ST; head $ST; tail -3 $ST; yq .gates $ST")"
caso "cat state.yaml com 2>/dev/null | head"          pass h1 "$(jbash "cat $ST 2>/dev/null | head")"
caso "git add/diff do state.yaml"                     pass h1 "$(jbash "git add $ST && git diff --cached $ST")"
caso "script da fábrica citando state.yaml"           pass h1 "$(jbash "python3 faber/scripts/requirements-gate.py $ST")"

echo "== H1 — git reset --hard / git clean -f =="
caso "git reset --hard -> ask"                        ask  h1 "$(jbash 'git reset --hard')"
caso "git clean -fdx -> ask"                          ask  h1 "$(jbash 'git clean -fdx')"
MODO="bypassPermissions"
caso "bypass: git reset --hard origin/x -> deny"      deny h1 "$(jbash 'git reset --hard origin/feature/TASK-999')"
caso "bypass: git clean -fdx -> deny"                 deny h1 "$(jbash 'git clean -fdx')"
caso "bypass: node -e process.env | tee out.txt"      pass h1 "$(jbash 'node -e "console.log(process.env.HOME)" | tee out.txt')"
MODO=""
caso "git reset --soft HEAD~1"                        pass h1 "$(jbash 'git reset --soft HEAD~1')"
caso "git clean -n (simulação)"                       pass h1 "$(jbash 'git clean -nd')"

echo "== H1 — trabalho legítimo segue livre =="
caso "commit citando push para main"                  pass h1 "$(jbash 'git commit -m "docs: explica push para main"')"
caso "commit citando git push --force para main"      pass h1 "$(jbash 'git commit -m "docs: git push --force para main é proibido"')"
caso "commit citando merge para develop"              pass h1 "$(jbash 'git commit -m "fix: corrige merge para develop"')"
caso "commit citando state.yaml e >"                  pass h1 "$(jbash 'git commit -m "chore: state.yaml > G2 só via script"')"
caso "commit citando rm .env"                         pass h1 "$(jbash 'git commit -m "chore: rm .env do exemplo"')"
caso "commit citando git reset --hard"                pass h1 "$(jbash 'git commit -m "docs: nunca use git reset --hard"')"
caso "commit com heredoc citando push origin main"    pass h1 "$(jbash $'git commit -m "$(cat <<\'EOF\'\nfeat: x\n\ngit push origin main nunca; don\'t\nEOF\n)"')"
caso "commit -F arquivo"                              pass h1 "$(jbash 'git commit -F /tmp/msg-push-main.txt')"
caso "git log --grep 'push main'"                     pass h1 "$(jbash "git log --oneline --grep 'push main' -5")"
caso "git diff develop...HEAD"                        pass h1 "$(jbash 'git diff develop...HEAD --stat')"
caso "git status"                                     pass h1 "$(jbash 'git status --short')"
caso "git fetch + merge origin/develop"               pass h1 "$(jbash 'git fetch origin develop && git merge origin/develop')"
caso "git rebase origin/develop"                      pass h1 "$(jbash 'git rebase origin/develop')"
caso "git checkout -b feature/TASK-2"                 pass h1 "$(jbash 'git checkout -b feature/TASK-2')"
caso "git push origin feature/TASK-1"                 pass h1 "$(jbash 'git push origin feature/TASK-1')"
caso "git push -u origin HEAD (feature)"              pass h1 "$(jbash 'git push -u origin HEAD')"
caso "npm test"                                       pass h1 "$(jbash 'npm test')"
caso "npm run lint && npm run build"                  pass h1 "$(jbash 'npm run lint && npm run build')"
caso "gh pr view"                                     pass h1 "$(jbash 'gh pr view 12 --json state,mergeable')"
caso "gh pr create citando merge e main"              pass h1 "$(jbash 'gh pr create --base develop --title "feat: merge do fluxo" --body "push para main só via PR"')"
caso "gh pr list --search merge"                      pass h1 "$(jbash 'gh pr list --search "merge"')"
caso "gh api GET pulls/5/merge (consulta)"            pass h1 "$(jbash 'gh api repos/o/r/pulls/5/merge')"
caso "echo citando git push origin main"              pass h1 "$(jbash 'echo "não rode git push origin main"')"
caso "grep por 'git push' na doc"                     pass h1 "$(jbash "grep -rn 'git push origin main' docs/")"
caso "faber/scripts/transition.sh"                    pass h1 "$(jbash 'faber/scripts/transition.sh TASK-1 specifying')"
caso "bash faber/scripts/evidence.sh ... test"        pass h1 "$(jbash 'bash faber/scripts/evidence.sh TASK-1 test -- npm test')"
caso "bash faber/scripts/gate-check.sh"               pass h1 "$(jbash 'bash faber/scripts/gate-check.sh TASK-1 developed')"
caso "faber/scripts/lane.sh TASK-1 check"            pass h1 "$(jbash 'faber/scripts/lane.sh TASK-1 check')"
caso "lane.sh fast com arquivos e --lines"            pass h1 "$(jbash 'bash faber/scripts/lane.sh TASK-1 fast src/a.js src/a.test.js --lines 40')"
caso "lane.sh full com --reason"                      pass h1 "$(jbash 'faber/scripts/lane.sh TASK-1 full --reason "escopo maior: git push e rota nova"')"

echo "== H1 — aspas simples, heredoc, here-string e pipe para shell =="
caso "commit 'msg; push para main'"                   pass h1 "$(jbash "git commit -m 'fix: corrige login; push para main bloqueado'")"
caso "commit 'msg #12 (push para main)'"              pass h1 "$(jbash "git commit -m 'fix: corrige #12 (push para main)'")"
caso "commit 'msg multilinha; push para main'"        pass h1 "$(jbash $'git commit -m \'docs: explica push para main\n\ncorpo com linha; ok\'')"
caso "commit 'merge de PR; gh pr merge'"              pass h1 "$(jbash "git commit -m 'feat: merge de PR; ver gh pr merge'")"
caso "gh pr create --body 'x; merge só pelo Owner'"   pass h1 "$(jbash "gh pr create --title 'TASK-1' --body 'Resumo: corrige login; merge só pelo Owner'")"
caso "commit 'nunca faça echo x > state.yaml'"        pass h1 "$(jbash "git commit -m 'docs: nunca faça echo x > state.yaml'")"
caso "commit -F- com heredoc citando push main"       pass h1 "$(jbash $'git commit -F- <<\'EOF\'\nfix: push para main\nEOF')"
caso "echo 'a\"b' ; git push origin main ; echo '\"'" deny h1 "$(jbash "echo 'a\"b' ; git push origin main ; echo '\"'")"
caso "bash com heredoc: git push origin main"         deny h1 "$(jbash $'bash <<\'EOF\'\ngit push origin main\nEOF')"
caso "sh -s com heredoc: gh pr merge 1"               deny h1 "$(jbash $'sh -s <<EOF\ngh pr merge 1\nEOF')"
caso "bash <<< 'git push origin main'"                deny h1 "$(jbash "bash <<< 'git push origin main'")"
caso "echo 'git push origin main' | bash"             deny h1 "$(jbash "echo 'git push origin main' | bash")"
caso "python3 - <<EOF grava state.yaml (yaml)"        deny h1 "$(jbash $'python3 - <<\'EOF\'\nimport yaml\np=\'faber/tasks/TASK-1/state.yaml\'\nd=yaml.safe_load(open(p))\nd[\'gates\'][\'G1\'][\'status\']=\'approved\'\nyaml.safe_dump(d,open(p,\'w\'))\nEOF')"
caso "python3 <<EOF open(state.yaml,'w')"             deny h1 "$(jbash $'python3 <<EOF\nopen(\'faber/tasks/TASK-1/state.yaml\',\'w\').write(\'x\')\nEOF')"
caso "bash com heredoc: sed -i no state.yaml"         deny h1 "$(jbash $'bash <<\'EOF\'\nsed -i \'\' s/pending/approved/ faber/tasks/TASK-1/state.yaml\nEOF')"
caso "echo y | bash script.sh (script em arquivo)"    pass h1 "$(jbash 'echo y | bash scripts/instalar.sh')"

echo "== H1 — state.yaml por variável, laço, glob ou xargs =="
caso "F=state.yaml; sed -i \"\$F\""                    deny h1 "$(jbash "F=faber/tasks/TASK-1/state.yaml; sed -i '' 's/pending/approved/' \"\$F\"")"
caso "for f in faber/tasks/*/state.yaml; sed -i"      deny h1 "$(jbash "for f in faber/tasks/*/state.yaml; do sed -i '' 's/pending/approved/' \"\$f\"; done")"
caso "ls .../state.yaml | xargs sed -i"               deny h1 "$(jbash "ls faber/tasks/*/state.yaml | xargs sed -i '' 's/pending/approved/'")"
caso "find -name state.yaml | xargs sed -i"           deny h1 "$(jbash "find faber/tasks -name state.yaml | xargs sed -i '' 's/pending/approved/'")"
caso "sed -i em faber/tasks/TASK-1/*.yaml"            deny h1 "$(jbash "sed -i '' 's/pending/approved/' faber/tasks/TASK-1/*.yaml")"
caso "ln -sf por cima do state.yaml"                  deny h1 "$(jbash 'ln -sf /tmp/x faber/tasks/TASK-1/state.yaml')"
caso "install por cima do state.yaml"                 deny h1 "$(jbash 'install -m644 /tmp/x faber/tasks/TASK-1/state.yaml')"
caso "rsync por cima do state.yaml"                   deny h1 "$(jbash 'rsync /tmp/x faber/tasks/TASK-1/state.yaml')"
caso "cat | sponge state.yaml"                        deny h1 "$(jbash 'cat /tmp/x | sponge faber/tasks/TASK-1/state.yaml')"
caso "awk -i inplace no state.yaml"                   deny h1 "$(jbash "awk -i inplace '{print}' faber/tasks/TASK-1/state.yaml")"

echo "== H1 — state.yaml por aspas \$'...' (\\xHH, \\NNN, \\uHHHH) e por find (-exec, | xargs) =="
for MODO in "" bypassPermissions; do
  while IFS= read -r c; do caso "${MODO:+bypass: }$c" deny h1 "$(jbash "$c")"; done <<'EOF'
sed -i x $'faber/tasks/TASK-1/stat\x65.yaml'
perl -pi -e s/a/b/ $'faber/tasks/TASK-1/stat\145.yaml'
echo x > $'faber/tasks/TASK-1/state.yaml'
cp /tmp/s $'faber/tasks/TASK-1/stat\x65.yaml' && echo $'it\'s'
echo "$(sed -i x $'faber/tasks/TASK-1/stat\x65.yaml')"
echo $'sed -i x faber/tasks/TASK-1/stat\x65.yaml' | bash
echo 'a$'$'sed -i x faber/tasks/TASK-1/stat\x65.yaml' | bash
find faber -name '*.yaml' -exec sed -i x {} +
find . -path '*TASK-1*' -name '*.yaml' | xargs sed -i x
find . -iname 'STATE.*' -exec perl -pi -e s/a/b/ {} \;
find faber/tasks -type f -exec cp /tmp/x {} \;
find . -name '*.yaml' | xargs -I{} cp /tmp/x {}
find . -name '*.yaml' | xargs cp /tmp/x
find . -name '*.yaml' -exec rsync /tmp/x {} -e ssh \;
find . -name '*.yaml' -exec rsync --remove-source-files {} /tmp/bk/ \;
find . -name '*.yaml' | xargs -I{} rsync -a --remove-source {} /tmp/bk/
find . -name '*.yaml' | xargs -I{} sh -c 'cp /tmp/x {}'
find . -name '*.yaml' -print0 | xargs -0 -n1 bash -c 'sed -i x "$1"' _
find . -name '*.yaml' -delete
find "$PWD" -name '*.y*ml' -print0 | xargs -0 sed -i '' s/a/b/
while read -r f; do sed -i x "$f"; done < <(find faber -name '*.yaml')
EOF
done
MODO=""
while IFS= read -r c; do caso "$c" pass h1 "$(jbash "$c")"; done <<'EOF'
find faber -name '*.yaml' -exec grep -n state {} +
find . -name '*.yaml' | xargs cat
find . -name '*.yaml' -exec ls -l {} \;
find . -name '*.md' -exec sed -i '' s/a/b/ {} +
find src -name '*.yaml' -exec sed -i x {} +
find . -name '*.yaml' ! -name 'stat*' -exec sed -i x {} +
find . -type d -empty -delete
find . -name '*.yaml' | xargs yamllint
find . -name '*.yaml' -exec cp {} /tmp/bk/ \;
find . -name '*.yaml' | xargs -I{} cp {} /tmp/bk/
find . -type f -name '*.yaml' -exec install -m 644 {} /tmp/x/ \;
find . -name '*.yaml' -exec cp -t /tmp/bk {} +
find . -name '*.yaml' | xargs -I{} rsync -a {} /tmp/bk/
find . -name '*.sh' | xargs -I{} bash -n {}
find src -name '*.yaml' | xargs -I{} sh -c 'wc -l {}'
printf $'a\tb\n'
git commit -m $'feat: x\n\npush para main e sed -i no state.yaml, explicados'
IFS=$'\n'; for f in $(ls); do echo "$f"; done
EOF

echo "== H1 — push por alias, ':' e push.default=matching =="
caso "git -c alias.x=push x origin main"              deny h1 "$(jbash 'git -c alias.x=push x origin main')"
caso "git push origin : (todas as correspondentes)"   deny h1 "$(jbash 'git push origin :')"
caso "git -c push.default=matching push origin"       deny h1 "$(jbash 'git -c push.default=matching push origin')"

echo "== H1 — texto não é gate-set, workflow-unlock nem path protegido =="
caso "commit citando gate-set G1 approved"            pass h1 "$(jbash "git commit -m 'feat: gate-set G1 approved pelo owner'")"
caso "grep -rn workflow-unlock faber/"                pass h1 "$(jbash 'grep -rn workflow-unlock faber/')"
caso "commit citando workflow-unlock"                 pass h1 "$(jbash "git commit -m 'docs: workflow-unlock explicado'")"
caso "cp .env.example /tmp/env.sample"                pass h1 "$(jbash 'cp .env.example /tmp/env.sample')"
MODO="bypassPermissions"
caso "bypass: grep -n tee em workflow (leitura)"      pass h1 "$(jbash 'grep -n tee .github/workflows/ci.yml')"
caso "bypass: cp .env.example /tmp (não é .env)"      pass h1 "$(jbash 'cp .env.example /tmp/env.sample')"
MODO=""

echo "== H1 — checkout/switch no mesmo comando, prefixos (timeout, nice) e opções do shell =="
caso "git checkout main && git push"                  deny h1 "$(jbash 'git checkout main && git push')"
caso "git switch develop; git push origin HEAD"       deny h1 "$(jbash 'git switch develop; git push origin HEAD')"
caso "git checkout -q main && git merge feature"      deny h1 "$(jbash 'git checkout -q main && git merge --no-ff feature/TASK-999')"
caso "git checkout -b feature/x develop && git push"  pass h1 "$(jbash 'git checkout -b feature/x develop && git push -u origin HEAD')"
caso "git checkout develop -- a.txt && git commit"    pass h1 "$(jbash 'git checkout develop -- a.txt && git commit -m x')"
caso "timeout 60 git push origin main"                deny h1 "$(jbash 'timeout 60 git push origin main')"
caso "timeout -s KILL 30 gh pr merge 1"               deny h1 "$(jbash 'timeout -s KILL 30 gh pr merge 1')"
caso "nice -n 5 git push origin develop"              deny h1 "$(jbash 'nice -n 5 git push origin develop')"
caso "stdbuf -oL git push origin main"                deny h1 "$(jbash 'stdbuf -oL git push origin main')"
caso "B=main; git push origin \$B"                    deny h1 "$(jbash 'B=main; git push origin $B')"
caso "bash -x gate-set G1 approved -> ask"            ask  h1 "$(jbash 'bash -x faber/scripts/gate-set.sh TASK-74 G1 approved --by owner')"
caso "timeout 60 gate-set G6 approved -> ask"         ask  h1 "$(jbash 'timeout 60 faber/scripts/gate-set.sh TASK-74 G6 approved --by owner')"
MODO="bypassPermissions"
caso "bypass: bash -e gate-set G8 approved -> ask"    ask  h1 "$(jbash 'bash -e faber/scripts/gate-set.sh TASK-74 G8 approved --by owner')"
caso "bypass: bash -x workflow-unlock -> ask"         ask  h1 "$(jbash 'bash -x faber/scripts/workflow-unlock.sh TASK-74 --by owner')"
MODO=""

echo "== H1 — citar state.yaml fora do argv que escreve não é escrita =="
caso "cp ... && git commit -m 'explica state.yaml'"   pass h1 "$(jbash "cp docs/a.md docs/b.md && git commit -m 'docs: explica state.yaml'")"
caso "rm -rf dist && git commit -am '... state.yaml'" pass h1 "$(jbash "rm -rf dist && npm run build && git commit -am 'fix: parse de state.yaml'")"
caso "tee doc com heredoc citando state.yaml"         pass h1 "$(jbash $'tee docs/fluxo.md <<\'EOF\'\nO state.yaml muda só por script.\nEOF')"
caso "npm test | tee log; grep -n state.yaml"         pass h1 "$(jbash 'npm test 2>&1 | tee /tmp/test.log; grep -n state.yaml src/*.ts')"
caso "cp README out/ && grep -c state.yaml README"    pass h1 "$(jbash 'mkdir -p out && cp README.md out/ && grep -c state.yaml README.md')"
caso "grep -l ... state.yaml | xargs sed -i"          deny h1 "$(jbash "grep -l pending faber/tasks/*/state.yaml | xargs sed -i '' 's/pending/approved/'")"
caso "patch no state.yaml"                            deny h1 "$(jbash 'patch faber/tasks/TASK-1/state.yaml < /tmp/p.diff')"
caso "vim -c no state.yaml"                           deny h1 "$(jbash "vim -c '%s/a/b/|wq' faber/tasks/TASK-1/state.yaml")"

echo "== H1 — embrulho não esconde (tabela: embrulho × comando de cada família) =="
# {} = o comando como argumentos; Q = o comando entre aspas simples
EMBRULHOS='sudo -u root {}
nice -n 5 {}
caffeinate -i {}
watch -n 5 {}
flock /tmp/l {}
strace -f {}
busybox timeout 5 {}
echo | xargs {}
find . -maxdepth 0 -exec {} \;
{ {}; }
bash -c Q
su -c Q
env -S Q
watch Q
script -q -c Q /dev/null
eval Q'
FAMILIAS='deny|git push origin main
deny|git push --all
deny|gh pr merge 1
deny|gh api -X PUT repos/o/r/pulls/5/merge
ask|git reset --hard HEAD~1
deny|sed -i s/a/b/ faber/tasks/TASK-1/state.yaml
ask|faber/scripts/gate-set.sh TASK-1 G1 approved --by owner
ask|faber/scripts/workflow-unlock.sh TASK-1'
while IFS= read -r w; do
  while IFS='|' read -r esp c; do
    q="'$c'"; w2="${w//"{}"/$c}"
    caso "${w2//Q/$q}" "$esp" h1 "$(jbash "${w2//Q/$q}")"
  done <<EOF
$FAMILIAS
EOF
done <<EOF
$EMBRULHOS
EOF

echo "== H1 — git/gh em qualquer posição, script em qualquer argumento, comando dentro de string =="
caso "setsid git push origin +main"                   deny h1 "$(jbash 'setsid git push origin +main')"
caso "chrt -f 1 git push origin :develop"             deny h1 "$(jbash 'chrt -f 1 git push origin :develop')"
caso "C='git push --all'; \$C (valor de atribuição)"  deny h1 "$(jbash "C='git push --all'; \$C")"
caso "{ git push origin main; } (grupo)"              deny h1 "$(jbash '{ git push origin main; }')"
caso "git -c alias.x='!git push origin main' x"       deny h1 "$(jbash "git -c alias.x='!git push origin main' x")"
caso "echo main | xargs git push origin"              deny h1 "$(jbash 'echo main | xargs git push origin')"
caso "echo main | xargs -I{} git push origin {}"      deny h1 "$(jbash 'echo main | xargs -I{} git push origin {}')"
caso "echo ... | xargs -I{} sh -c '{}'"               deny h1 "$(jbash "echo 'git push origin main' | xargs -I{} sh -c '{}'")"
caso "git push -u origin \"\$(git branch ...)\""      pass h1 "$(jbash 'git push -u origin "$(git branch --show-current)"')"
caso "bash -eo pipefail gate-set G1 approved"         ask  h1 "$(jbash 'bash -eo pipefail faber/scripts/gate-set.sh TASK-1 G1 approved --by owner')"
caso "bash --rcfile x gate-set G6 approved"           ask  h1 "$(jbash 'bash --rcfile /dev/null faber/scripts/gate-set.sh TASK-1 G6 approved --by owner')"
caso ". gate-set G8 approved"                         ask  h1 "$(jbash '. faber/scripts/gate-set.sh TASK-1 G8 approved --by owner')"
caso "source workflow-unlock"                         ask  h1 "$(jbash 'source faber/scripts/workflow-unlock.sh TASK-1')"
caso "git bisect run gate-set G1 approved"            ask  h1 "$(jbash 'git bisect run faber/scripts/gate-set.sh TASK-1 G1 approved --by owner')"
caso "git bisect run workflow-unlock"                 ask  h1 "$(jbash 'git bisect run faber/scripts/workflow-unlock.sh TASK-1')"
caso "gate-set G2 --note citando G1 approved"         pass h1 "$(jbash 'faber/scripts/gate-set.sh TASK-1 G2 approved --by cto --note "G1 approved antes"')"

echo "== H1 — piso: o texto bruto da v2.0.0 vale onde o argv não vê =="
caso "awk system(git push origin main)"               deny h1 "$(jbash "awk 'BEGIN{system(\"git push origin main\")}'")"
caso "git status; \$(printf git) push origin main"    deny h1 "$(jbash 'git status; $(printf git) push origin main')"
caso "G=G1; gate-set \$G approved"                    ask  h1 "$(jbash 'G=G1; faber/scripts/gate-set.sh TASK-1 $G approved --by owner')"
caso "for g in G1; do gate-set \$g approved"          ask  h1 "$(jbash 'for g in G1; do faber/scripts/gate-set.sh TASK-1 $g approved --by owner; done')"
caso "git log --grep 'push main' (argv já julgou)"    pass h1 "$(jbash "git log --oneline --grep 'push main'")"
caso "printf citando git push origin main (leitor)"   pass h1 "$(jbash "printf '%s\n' 'git push origin main'")"

echo "== H1 — state.yaml: só leitor, git e script da fábrica citam =="
caso "flock /tmp/l sed -i ... state.yaml"             deny h1 "$(jbash 'flock /tmp/l sed -i s/a/b/ faber/tasks/TASK-1/state.yaml')"
caso "f=.../state.yaml; rm \"\$f\""                   deny h1 "$(jbash 'f=faber/tasks/TASK-1/state.yaml; rm "$f"')"
caso "ls .../state.yaml | xargs rm"                   deny h1 "$(jbash 'ls faber/tasks/*/state.yaml | xargs rm')"
caso "python3 -c lendo o state.yaml (conservador)"    deny h1 "$(jbash "python3 -c \"import yaml; print(yaml.safe_load(open('faber/tasks/TASK-1/state.yaml')))\"")"
caso "cat state.yaml > \$OUT (alvo solto)"            deny h1 "$(jbash 'cat faber/tasks/TASK-1/state.yaml > $OUT')"
caso "gh pr create --title state.yaml && rm /tmp/pr"  pass h1 "$(jbash 'gh pr create --base develop --title "feat(TASK-2): gates no state.yaml" --body-file /tmp/pr.md && rm /tmp/pr.md')"
caso "gh issue comment --body state.yaml && rm -f"    pass h1 "$(jbash 'gh issue comment 2 --body "G2 aprovado; state.yaml atualizado por gate-set" && rm -f /tmp/c.md')"
caso "grep -n state.yaml README | tee /tmp/hits"      pass h1 "$(jbash 'grep -n "state.yaml" README.md | tee /tmp/hits.txt')"
caso "yq .gates state.yaml | tee /tmp/g.txt"          pass h1 "$(jbash 'yq .gates faber/tasks/TASK-1/state.yaml | tee /tmp/g.txt')"
caso "cat > refinement.md com heredoc citando state"  pass h1 "$(jbash $'cat > refinement.md <<\'EOF\'\n`ui_impact: false` no state.yaml\nEOF')"
caso "for f in .../state.yaml; do cat \"\$f\""        pass h1 "$(jbash 'for f in faber/tasks/*/state.yaml; do cat "$f"; done')"
caso "while read; done < state.yaml"                  pass h1 "$(jbash 'while read -r l; do echo "$l"; done < faber/tasks/TASK-1/state.yaml')"

echo "== H1 — branch ao longo do comando (checkout/switch/worktree) =="
caso "checkout develop .. checkout feature .. merge"  pass h1 "$(jbash 'git checkout develop && git pull && git checkout feature/TASK-999 && git merge develop')"
caso "checkout develop && checkout -b .. && commit"   pass h1 "$(jbash 'git checkout develop && git checkout -b feature/TASK-6 && git commit --allow-empty -m init')"
caso "checkout -t origin/main && git push"            deny h1 "$(jbash 'git checkout -t origin/main && git push')"
caso "switch --track origin/develop && commit"        deny h1 "$(jbash 'git switch --track origin/develop && git commit -m x')"
caso "worktree add ../w main && cd ../w && push"      deny h1 "$(jbash 'git worktree add ../w main && cd ../w && git push')"
caso "worktree add -b feature/z ../z develop; push"   pass h1 "$(jbash 'git worktree add -b feature/z ../z develop && cd ../z && git push -u origin HEAD')"

echo "== H1 — commit/push/merge olham a branch de onde o git roda (cd, -C) =="
# depois de todos os outros casos: cria develop e main como worktrees do sandbox
git -C "$SB" worktree add -q "$SB/.wt/dev" -b develop 2>/dev/null
git -C "$SB" worktree add -q "$SB/.wt/main" -b main 2>/dev/null
jbashd() { python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]},"cwd":sys.argv[2]}))' "$2" "$1"; }
caso "sessão em develop: cd <feature> && git commit"  pass h1 "$(jbashd "$SB/.wt/dev" "cd $SB && git commit -m 'feat: x'")"
caso "sessão em develop: git -C <feature> push"       pass h1 "$(jbashd "$SB/.wt/dev" "git -C $SB push -u origin HEAD")"
caso "sessão na feature: git -C <develop> push"       deny h1 "$(jbashd "$SB" 'git -C .wt/dev push')"
caso "sessão na feature: git -C <develop> commit"     deny h1 "$(jbashd "$SB" 'git -C .wt/dev commit -m x')"
caso "sessão na feature: cd <develop> && git push"    deny h1 "$(jbashd "$SB" 'cd .wt/dev && git push')"
caso "sessão na feature: cd <main>; git merge"        deny h1 "$(jbashd "$SB" 'cd .wt/main; git merge feature/TASK-1')"

echo "== H1 — sessão na main: diretório que não se resolve e troca que pode ter falhado =="
git -C "$SB" branch feature/TASK-1 2>/dev/null
M="$SB/.wt/main"
caso "main: cd \"\$(git rev-parse ...)\" && git push"   deny h1 "$(jbashd "$M" 'cd "$(git rev-parse --show-toplevel)" && git push')"
caso "main: cd \"\$PWD\" && git push"                    deny h1 "$(jbashd "$M" 'cd "$PWD" && git push')"
caso "main: git -C \"\$(pwd)\" commit"                   deny h1 "$(jbashd "$M" 'git -C "$(pwd)" commit -m x')"
caso "main: cd ~+ && git commit"                       deny h1 "$(jbashd "$M" 'cd ~+ && git commit -m x')"
caso "main: cd nao-existe; git push"                   deny h1 "$(jbashd "$M" 'cd nao-existe; git push')"
caso "main: checkout feature/nao-existe; commit"       deny h1 "$(jbashd "$M" 'git checkout feature/nao-existe; git commit -m x')"
caso "main: switch -c <já existe>; git push"           deny h1 "$(jbashd "$M" 'git switch -c feature/TASK-1; git push')"
caso "main: checkout -b x || true; git commit"         deny h1 "$(jbashd "$M" 'git checkout -b feature/TASK-1 || true; git commit -m x')"
caso "main: stash; checkout feature; pop; commit"      deny h1 "$(jbashd "$M" 'git stash; git checkout feature/TASK-1; git stash pop; git commit -am x')"
caso "main: checkout -b feature && commit (&&)"        pass h1 "$(jbashd "$M" 'git checkout -b feature/TASK-77 && git commit --allow-empty -m init')"
caso "develop: cd <wt> && cat > handoff <<EOF commit" pass h1 "$(jbashd "$SB/.wt/dev" $'cd .claude/worktrees/TASK-1 && cat > faber/tasks/TASK-1/handoffs/05.md <<\'EOF\'\nCommits feitos; git commit -m na feature.\nEOF')"

echo "== H1 — checkout de arquivo e checkout - na feature =="
caso "checkout develop src/app.js && commit"           pass h1 "$(jbash 'git checkout develop src/app.js && git commit -m "fix: traz app.js do develop"')"
caso "checkout main package-lock.json && commit"       pass h1 "$(jbash 'git checkout main package-lock.json && git commit -m x')"
caso "checkout develop .. checkout - && merge"         pass h1 "$(jbash 'git checkout develop && git pull && git checkout - && git merge develop')"
caso "checkout develop .. switch - && merge"           pass h1 "$(jbash 'git checkout develop && git pull && git switch - && git merge develop')"
caso "checkout feature .. checkout - && push (develop)" deny h1 "$(jbash 'git checkout develop && git checkout feature/TASK-1 && git checkout - && git push')"

echo "== H1 — escrita em path do H2 atrás de embrulho ou xargs =="
for c in 'ls .github/workflows/*.yml | xargs sed -i s/a/b/' 'echo .env | xargs rm' 'find . -name .env -exec rm {} \;' \
         'flock /tmp/l cp /tmp/x .env' 'strace -f cp /tmp/x .env' 'doas rm .env' \
         $'bash -c "$(cat <<\'EOF\'\ncp /tmp/x .github/workflows/ci.yml\nEOF\n)"'; do
  caso "${c%%$'\n'*}" ask h1 "$(jbash "$c")"
done
MODO="bypassPermissions"
caso "bypass: echo .env | xargs rm"                    deny h1 "$(jbash 'echo .env | xargs rm')"
caso "bypass: flock /tmp/l cp /tmp/x .env"             deny h1 "$(jbash 'flock /tmp/l cp /tmp/x .env')"
MODO=""
caso "git rm --cached .env.example (não é .env)"       pass h1 "$(jbash 'git rm --cached .env.example')"

echo "== H1 — texto bruto (pipe para shell, aspas \$'...', barra no fim) com as regras novas de push =="
for c in "echo 'git push --all' | bash" "echo 'git push --all' | sh -s" "printf '%s\n' 'git push --mirror' | sh" \
         "echo x | xargs -I{} bash -c 'git push --all'" "echo \$'it\\'s'; git push --all" 'git push --all \' \
         "echo 'git push origin +main' | bash" "echo 'sed -i s/a/b/ faber/tasks/TASK-1/state.yaml' | bash" \
         "echo 'git checkout HEAD~1 -- faber/tasks/TASK-1/state.yaml' | bash" \
         "echo \$'it\\'s'; git checkout HEAD~1 -- faber/tasks/TASK-1/state.yaml"; do
  caso "$c" deny h1 "$(jbash "$c")"
done

echo "== H1 — config que muda o push, expansão com padrão, delimitador de heredoc =="
caso "git -c remote.origin.push=refs/heads/main push"  deny h1 "$(jbash 'git -c remote.origin.push=refs/heads/main push')"
caso "git config remote.origin.push ... && git push"   deny h1 "$(jbash 'git config remote.origin.push refs/heads/main && git push')"
caso "git config alias.p push && git p origin main"    deny h1 "$(jbash 'git config alias.p push && git p origin main')"
caso "git config push.default matching"                deny h1 "$(jbash 'git config push.default matching')"
caso "git config user.name x (livre)"                  pass h1 "$(jbash 'git config user.name "Fulano de Tal"')"
caso "git push origin \${B:-main}"                     deny h1 "$(jbash 'git push origin ${B:-main}')"
caso "<<'E'OF ... EOF; git push --all"                 deny h1 "$(jbash $'cat <<\'E\'OF\nx\nEOF\ngit push --all')"
caso "<<'E'OF ... EOF; sed -i no state.yaml"           deny h1 "$(jbash $'cat <<\'E\'OF\nx\nEOF\nsed -i s/pending/approved/ faber/tasks/TASK-1/state.yaml')"
caso "<<\\EOF ... EOF; cp por cima do state.yaml"      deny h1 "$(jbash $'cat <<\\EOF\nx\nEOF\ncp /tmp/s.yaml faber/tasks/TASK-1/state.yaml')"

echo "== H1 — state.yaml: formas exóticas de escrever e leituras legítimas =="
for c in 'sort -o faber/tasks/TASK-1/state.yaml /tmp/x' 'uniq /tmp/x faber/tasks/TASK-1/state.yaml' \
         "echo x > 'faber/tasks/TASK-1/state'.yaml" 'echo x > faber/tasks/TASK-1/sta""te.yaml' \
         'echo x > faber/tasks/TASK-1/state\.yaml' 'rm faber/tasks/TASK-1/sta{te,}.yaml' \
         'sed -i s/a/b/ faber/tasks/TASK-1/sta{te,xx}.yaml' 'cd faber/tasks/TASK-1 && sed -i s/a/b/ *.yaml' \
         'cd faber/tasks/TASK-1 && cp /tmp/x stat?.yaml'; do
  caso "$c" deny h1 "$(jbash "$c")"
done
for c in '{ cat faber/tasks/TASK-1/state.yaml; }' 'sort faber/tasks/TASK-1/state.yaml' \
         'if [[ -f faber/tasks/TASK-1/state.yaml ]]; then cat faber/tasks/TASK-1/state.yaml; fi' \
         '[[ -s faber/tasks/TASK-1/state.yaml ]] && grep state: faber/tasks/TASK-1/state.yaml' \
         'W=/tmp; cd $W; cat faber/tasks/TASK-1/state.yaml' 'cd "$(git rev-parse --show-toplevel)" && cat faber/tasks/TASK-1/state.yaml' \
         'diff <(git show HEAD:faber/tasks/TASK-1/state.yaml) faber/tasks/TASK-1/state.yaml' \
         'export ST=faber/tasks/TASK-1/state.yaml; yq .state $ST' 'cd faber/tasks/TASK-1 && cat *.md'; do
  caso "$c" pass h1 "$(jbash "$c")"
done
caso "tee >(cat > state.yaml)"                         deny h1 "$(jbash 'echo x | tee >(cat > faber/tasks/TASK-1/state.yaml)')"
caso "bash -c \"\$(cat <<EOF sed -i state.yaml)\""     deny h1 "$(jbash $'bash -c "$(cat <<\'EOF\'\nsed -i s/a/b/ faber/tasks/TASK-1/state.yaml\nEOF\n)"')"
caso "cat > x.sh <<EOF (git push main) ; bash x.sh"    deny h1 "$(jbash $'cat > /tmp/x.sh <<\'EOF\'\ngit push origin main\nEOF\nbash /tmp/x.sh')"

echo "== H1 — texto de documento e mensagem não é comando (heredoc, --reason, título, comentário) =="
HD='cat > faber/tasks/TASK-1/handoffs/x.md <<'"'EOF'"$'\n'
for c in "${HD}Doc: o CTO não usa git reset --hard nem git clean -f na demanda."$'\nEOF' \
         "${HD}Próximo: roda \`faber/scripts/gate-set.sh TASK-1 G5 approved --by cto\`."$'\nG1 já foi aprovado.\nEOF' \
         $'cat <<\'EOF\' > faber/tasks/TASK-1/devsecops.md\n- Sem mudança em .github/workflows (workflow-unlock não é necessário).\nEOF' \
         "${HD}git push só da feature/TASK-1; main e develop só via PR."$'\nEOF' \
         "${HD}O Owner fará gh pr merge? Não, merge na main é manual."$'\nEOF' \
         $'git commit -F - <<\'EOF\'\ndocs: fluxo\n\ngit push origin main é proibido\nEOF' \
         $'git commit -F- <<\'EOF\'\ndocs: x\n\ngate-set G6 approved fica com o Owner.\nEOF' \
         $'gh pr create --base develop --title x --body-file - <<\'EOF\'\nGates G1..G7 approved (gate-set). Merge para develop.\nEOF' \
         'faber/scripts/transition.sh TASK-1 in-development --reason "dev rodou git reset --hard por engano; refazer"' \
         'faber/scripts/new-task.sh bug "git push da feature para develop falha no CI"' \
         'faber/scripts/board.sh comment 1 "G5 approved pelo CTO; aguardando G6 do Owner (gate-set)"' \
         'git commit -m "ci: docker push só no pipeline"' 'git commit -m "docs: db push só pelo Owner"'; do
  caso "${c%%$'\n'*}" pass h1 "$(jbash "$c")"
done
caso "cat <<EOF | bash (git push main) segue deny"     deny h1 "$(jbash $'cat <<\'EOF\' | bash\ngit push origin main\nEOF')"
caso "board.sh comment 1 + gate-set G1 approved"       ask  h1 "$(jbash 'faber/scripts/board.sh comment 1 ok && faber/scripts/gate-set.sh TASK-1 G1 approved --by owner')"
caso "echo 'terraform destroy' | bash segue deny"      deny h1 "$(jbash "echo 'terraform destroy' | bash")"

echo "== H1 — heredoc sem aspas executa crase e \$(...); redirecionamento não é argumento =="
for c in $'cat > a.md <<EOF\nPasso: `gh pr merge 12 --squash`.\nEOF' \
         $'git commit -F - <<EOF\n$(git push origin main)\nEOF' \
         $'gh pr create --base develop --title x --body-file - <<EOF\nDepois: `git push origin develop`\nEOF' \
         $'cat <<< x\ngit push --all' 'gh 2>/dev/null pr merge 12' \
         'git checkout develop 2>&1 && git pull && git merge feature/TASK-1 && git push' \
         'git checkout main 2>/dev/null && git merge feature/TASK-1' \
         'git checkout main>/dev/null && git commit -am x' 'git checkout develop 2> /tmp/e; git push'; do
  caso "${c//$'\n'/~}" deny h1 "$(jbash "$c")"
done
for c in $'cat > a.md <<EOF\n`git reset --hard`\nEOF' $'cat > a.md <<EOF\n$(docker push img)\nEOF' \
         'git commit -m "$(docker push img)"' \
         'echo G6 | xargs -I{} faber/scripts/gate-set.sh TASK-1 {} approved --by owner'; do
  caso "${c//$'\n'/~}" ask h1 "$(jbash "$c")"
done
for c in $'cat > a.md <<\'EOF\'\nPasso: `gh pr merge 12 --squash`.\nEOF' \
         $'cat > a.md <<EOF\ngit push origin main é proibido\nEOF' \
         'git push origin feature/TASK-999 2>&1 | tail -3' 'git commit -m "nota <a@b.c>" 2>&1 && git push 2>/dev/null' \
         'echo G5 | xargs -I{} faber/scripts/gate-set.sh TASK-1 {} approved --by cto'; do
  caso "${c//$'\n'/~}" pass h1 "$(jbash "$c")"
done

echo "== H1 — sessão na main: checkout de nome que não é branch não troca a branch =="
for c in 'git checkout apagado.ts && git commit -am x' "git checkout '*.ts' && git commit -am x" \
         'git checkout v1.0 && git push'; do
  caso "main: $c" deny h1 "$(jbashd "$M" "$c")"
done
for c in 'git checkout feature/TASK-1 && git commit -am x' 'git checkout feature/TASK-1 2>&1 && git push' \
         'git checkout -b feature/nova && git commit -am x'; do
  caso "main: $c" pass h1 "$(jbashd "$M" "$c")"
done

echo "== H1 — glob em evidence/ e handoffs/ não é o state.yaml =="
caso "kill \$(cat pid); sed -n evidence/*qa.log"       pass h1 "$(jbash 'kill $(cat /tmp/x.pid); sed -n 17,100p faber/tasks/TASK-1/evidence/*qa.log')"
caso "sed -i em evidence/../*.yaml"                    deny h1 "$(jbash 'sed -i s/a/b/ faber/tasks/TASK-1/evidence/../*.yaml')"
caso "sed -i em faber/tasks/*/*.yaml"                  deny h1 "$(jbash 'sed -i s/a/b/ faber/tasks/*/*.yaml')"

echo "== H1 — troca literal do sed dentro da pasta da tarefa =="
T="cd faber/tasks/TASK-1 && "
caso "sed -i 's#[a]*#b#' handoffs/x.md"                pass h1 "$(jbash "${T}sed -i '' 's#^e: \\[a.log\\]#e: [b.log]#' handoffs/x.md")"
caso "sed -i 's/[a]/b/' st*"                           deny h1 "$(jbash "${T}sed -i '' 's/[a]/b/' st*")"
caso "sed -i 's/[a]/b/' state.yaml"                    deny h1 "$(jbash "${T}sed -i '' 's/[a]/b/' state.yaml")"
caso "sed com w"                                       deny h1 "$(jbash "${T}sed 's/[a]/b/w state.yaml' x.md")"
caso "sed com e"                                       deny h1 "$(jbash "${T}sed 's/.*/rm st*/e' x.md")"
caso "sed com e depois de ;"                           deny h1 "$(jbash "${T}sed 's/[a]/b/;1e rm st*' x.md")"
caso "sed com aspas duplas e variável"                 deny h1 "$(jbash "${T}sed -i '' \"s/a/\$X/\" x.md")"
caso "perl -pi com glob"                               deny h1 "$(jbash "${T}perl -e 'unlink <st*>'")"

echo "== H1 — checkout/restore que traz o state.yaml de volta (deny em qualquer modo) =="
CHK=$(cat <<'EOF'
git checkout HEAD~1 -- faber/tasks/TASK-1/state.yaml
git checkout -- faber/tasks/TASK-1/state.yaml
git checkout HEAD~1 faber/tasks/TASK-1/state.yaml
git checkout abc123 -- faber/tasks/TASK-1
git checkout abc123 -- faber/tasks/
git checkout HEAD~1 -- 'faber/tasks/*/state.yaml'
git restore faber/tasks/TASK-1/state.yaml
git restore --source=HEAD~2 faber/tasks/TASK-1/state.yaml
git restore -s HEAD~2 -- faber/tasks/TASK-1/
git restore --source HEAD~2 faber/tasks
git restore --staged --worktree --source=HEAD~1 faber/tasks/TASK-1/state.yaml
cd faber/tasks/TASK-1 && git checkout HEAD~1 -- state.yaml
cd faber/tasks/TASK-1 && git restore --source=HEAD~1 .
git -C faber/tasks/TASK-1 restore state.yaml
git checkout HEAD~3 -- .
git checkout HEAD~3 .
git restore --source=HEAD~3 faber
git restore -s HEAD~3 :/
git checkout HEAD~1 -- '*.yaml'
git checkout HEAD~1 -- ':(glob)faber/**/state.yaml'
git checkout HEAD~1 -- ':!src'
git checkout HEAD~1 -- ':^src'
git checkout HEAD~1 -- ':(exclude)src'
git checkout HEAD~1 -- ':/!src'
git checkout HEAD~1 -- ':(icase)FABER'
git checkout HEAD~1 -- ':(literal)faber/tasks'
git checkout HEAD~1 -- ':(glob,top)faber/tasks'
git checkout --pathspec-from-file=x HEAD~1
git restore --source=HEAD~1 --pathspec-from-file=l
git checkout HEAD~1 -- "$(pwd)/faber"
git checkout HEAD~1 -- ~+/faber
git checkout HEAD~1 -- {faber,src}
git checkout HEAD~1 -- fa{b,c}er
git restore --source=HEAD~1 -- {faber,x}
git checkout HEAD~1 -- fabe{r..s}
set -- $s; rm faber/tasks/TASK-1/evidence*/../state.yaml
set -- $s; rm faber/tasks/TASK-1/evidence*/../s*
set -- $s; rm faber/tasks/TASK-1/*e*
set -- $s; rm faber/tasks/TASK-1/evidence{,/../s*}
git checkout HEAD~1 -- {src,{x,faber}}/
git reset HEAD~1 -- faber/tasks/TASK-1/state.yaml
git reset -q abc123 faber/tasks/TASK-1
git checkout-index -f faber/tasks/TASK-1/state.yaml
git checkout-index -fa
git read-tree -m -u HEAD~1
git checkout -- faber/tasks/TASK-1/state.yaml src/a.txt
echo faber | xargs git checkout HEAD~1 --
EOF
)
for MODO in "" bypassPermissions; do
  while IFS= read -r c; do caso "${MODO:-normal}: $c" deny h1 "$(jbash "$c")"; done <<EOF
$CHK
EOF
done
MODO=""
while IFS= read -r c; do caso "$c" pass h1 "$(jbash "$c")"; done <<'EOF'
git checkout feature/TASK-1
git switch feature/TASK-1
git worktree add ../wt feature/TASK-1
git checkout develop -- src/a.txt
git restore src/a.txt
git checkout -- .
git restore .
git restore --staged .
git checkout HEAD~1 -- src/
git checkout HEAD~1 -- 'src/*.ts'
git checkout HEAD~1 -- src/{a,b}.ts
git checkout develop -- {package.json,README.md}
set -- $s; ls faber/tasks/TASK-1/evidence*
git checkout develop -- {src,lib}/x.js
git restore --source=develop {a,b}.txt
git reset HEAD -- faber/tasks/TASK-1/state.yaml
git reset HEAD .
git reset HEAD~1
git reset src/a.txt
git reset develop -- src/a.txt
git read-tree HEAD
git restore faber/tasks/TASK-1/evidence/01-test.log
git show HEAD~1:faber/tasks/TASK-1/state.yaml
git diff HEAD~1 -- faber/tasks/TASK-1/state.yaml
git checkout "$REF" -- src/a.txt
git checkout HEAD~1 -- ':(glob)src/**/*.ts'
cd src && git checkout HEAD~1 -- ':(icase)A.TXT'
EOF

echo "== H1 — pular os hooks do git: aviso; com no-verify em FABER_GUARDS_BLOCK, deny =="
NV=$(cat <<'EOF'
git commit --no-verify -m x
git commit -n -m x
git commit -anm x
git commit -an -m x
git commit --no-verif -m x
git commit --no-v -m x
git push --no-verify
git push origin feature/TASK-1 --no-verify
git -c core.hooksPath=/dev/null commit -m x
git -c CORE.HOOKSPATH= commit -m x
git -ccore.hooksPath=/x commit -m x
git --config-env=core.hooksPath=X commit -m x
HUSKY=0 git commit -m x
HUSKY=0 git push
env HUSKY=0 git commit -m x
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null git commit -m x
SKIP=eslint git commit -m x
LEFTHOOK=0 git push
git config core.hooksPath .husky
git config --global core.hooksPath /dev/null
git config set core.hooksPath x
chmod -x .husky/pre-commit
chmod 644 .git/hooks/pre-commit
rm -rf .husky
mv .git/hooks/pre-commit /tmp/pc
git -C ../x commit --no-verify -m y
git merge --no-verify feature/x
git rebase --no-verify main
git cherry-pick abc --no-verify
git commit -m x --no-verify
git commit -sn -m x
export HUSKY=0; git commit -m x
EOF
)
while IFS= read -r c; do caso "$c" warn h1 "$(jbash "$c")"; done <<EOF
$NV
EOF
while IFS= read -r c; do caso "$c" pass h1 "$(jbash "$c")"; done <<'EOF'
git commit -m 'docs: explica --no-verify e HUSKY=0'
git commit -m "-n"
git commit -mn
git commit -uno -m x
git commit -S -m x
git commit -am x
git commit --amend --no-edit
git commit --message=--no-verify
git push -n origin feature/TASK-1
git push --dry-run
git log -n 5
git log --no-verify
git commit -F msg.txt
git commit -m x -- -n
grep -r -- --no-verify .
echo HUSKY=0
git diff --no-index a b
git commit --no-edit --amend
git status
git push --no-thin
npm test -- --no-verify
git commit -t n
git commit -C HEAD
git commit --fixup -n
git config core.hooksPath
git config --get core.hooksPath
git config --unset core.hooksPath
chmod +x .husky/pre-commit
git -c user.name=x commit -m y
HUSKY=1 git commit -m x
git stash -u
git clean -n
EOF
caso "deny de outra regra vence o aviso (push main)"   deny h1 "$(jbash 'git commit --no-verify -m x && git push origin main')"
caso "log.md da TASK-999 ganha AVISO[no-verify]"       32 - "$(grep -c 'AVISO\[no-verify\]: H1: ' "$DEM/log.md" 2>/dev/null)"

echo "== H2 — config de lint existente: aviso; com lint-config na lista, ask (bypass: deny) =="
echo '{}' > "$SB/.eslintrc.json"; echo 'export default []' > "$SB/eslint.config.base.mjs"
echo '{}' > "$SB/tsconfig.json"; echo 'export default {}' > "$SB/vite.config.ts"; echo dist > "$SB/.eslintignore"
caso ".eslintrc.json existente"                        warn h2 "$(jedit '.eslintrc.json')"
caso "eslint.config.base.mjs existente"                warn h2 "$(jedit 'eslint.config.base.mjs')"
caso ".eslintignore existente"                         warn h2 "$(jedit '.eslintignore')"
caso ".eslintrc.json novo (criar config é livre)"      pass h2 "$(jedit 'pacote/.eslintrc.json')"
caso "vite.config.ts (build, não lint)"                pass h2 "$(jedit 'vite.config.ts')"
caso "tsconfig.json (build, não lint)"                 pass h2 "$(jedit 'tsconfig.json')"
mkdir -p "$SB/.husky"; echo 'npm test' > "$SB/.husky/pre-commit"; echo 'repos: []' > "$SB/.pre-commit-config.yaml"
echo 'pre-commit: {}' > "$SB/lefthook.yml"
caso ".husky/pre-commit existente (hook do git)"       warn h2 "$(jedit '.husky/pre-commit')"
caso ".pre-commit-config.yaml existente"               warn h2 "$(jedit '.pre-commit-config.yaml')"
caso "lefthook.yml existente"                          warn h2 "$(jedit 'lefthook.yml')"
caso ".husky/commit-msg novo (criar é livre)"          pass h2 "$(jedit '.husky/commit-msg')"
caso "log.md da TASK-999 ganha AVISO[lint-config]"     6 - "$(grep -c "AVISO\[lint-config\]: H2: '" "$DEM/log.md" 2>/dev/null)"
echo 'FABER_GUARDS_BLOCK="lint-config,no-verify"' >> "$SB/faber/config/faber.env"
caso "lint-config na lista: ask"                       ask  h2 "$(jedit '.eslintrc.json')"
caso "lint-config na lista: .husky/pre-commit ask"     ask  h2 "$(jedit '.husky/pre-commit')"
caso "vite.config.ts com a lista: pass"                pass h2 "$(jedit 'vite.config.ts')"
MODO="bypassPermissions"
caso "lint-config na lista, bypass: deny"              deny h2 "$(jedit 'eslint.config.base.mjs')"
caso "lista, bypass: lefthook.yml deny"                deny h2 "$(jedit 'lefthook.yml')"
MODO=""
while IFS= read -r c; do caso "lista: $c" deny h1 "$(jbash "$c")"; done <<EOF
$NV
EOF
FABER_GUARDS_BLOCK="" caso "variável de ambiente vazia não afrouxa a lista"  deny h1 "$(jbash 'git commit -n -m x')"
caso "git commit -m x com a lista: pass"               pass h1 "$(jbash 'git commit -m x')"
echo 'FABER_GUARDS_BLOCK=""' >> "$SB/faber/config/faber.env"

echo "== Evidência só cresce (em qualquer modo) =="
E1="faber/tasks/TASK-999/evidence"; mkdir -p "$SB/$E1" "$SB/faber/bootstrap/evidence"
echo log > "$SB/$E1/01-test.log"; echo log > "$SB/faber/bootstrap/evidence/01-lint.log"; echo x > "$SB/novo.log"
while IFS= read -r c; do caso "evidência: $c" deny h1 "$(jbash "$c")"; done <<EOF
rm -f $E1/1[0-2]-*post-merge.log
rm $E1/01-test.log
cd $E1 && rm -f *.log
cd faber/tasks && rm -rf TASK-999
rm -rf faber/tasks/TASK-999/
rm -rf faber/tasks/*
rm -rf faber
git rm -q $E1/01-test.log
mv $E1/01-test.log /tmp/
mv novo.log $E1/01-test.log
echo x > $E1/01-test.log
echo x >> $E1/01-test.log
echo x | tee $E1/01-test.log
cp novo.log $E1/01-test.log
cp novo.log faber/bootstrap/evidence/01-lint.log
sed -i s/1/0/ $E1/01-test.log
truncate -s 0 $E1/01-test.log
find $E1 -name '*.log' -delete
find faber/tasks/TASK-999/evidence -type f -exec rm {} +
ls $E1/*.log | xargs rm -f
bash -c "rm -f $E1/01-test.log"
flock /tmp/l rm $E1/01-test.log
EOF
while IFS= read -r c; do caso "evidência livre: $c" pass h1 "$(jbash "$c")"; done <<EOF
cat $E1/01-test.log
grep -c x $E1/01-test.log > /tmp/n.txt
cp novo.log $E1/02-novo.log
cp $E1/01-test.log /tmp/
echo x > $E1/03-x.log
mv novo.log $E1/
git rm --cached $E1/01-test.log
git add $E1 && git commit -m "rm evidence antiga"
rm -rf dist evidence.tmp
rm faber/bootstrap/rascunho.md
faber/scripts/evidence.sh TASK-999 lint -- npm run lint
EOF
caso "H2: Write em evidência gravada"                  deny h2 "$(jedit "$E1/01-test.log")"
caso "H2: evidência nova"                              pass h2 "$(jedit "$E1/09-nova.log")"

echo "== Modo autônomo desligado: nada muda =="
MODO="bypassPermissions"
caso "ssh sem contrato"                                pass h1 "$(jbash 'ssh qualquer uptime')"
caso "contrato em rascunho é editável"                 pass h2 "$(jedit 'faber/autonomy/contract.yaml')"
caso "workflow-unlock segue ask"                       ask  h1 "$(jbash 'faber/scripts/workflow-unlock.sh TASK-1 --by owner')"
caso "autonomy.sh start: ask mesmo em bypass"          ask  h1 "$(jbash 'faber/scripts/autonomy.sh start --by owner')"
caso "autonomy.sh start por bash -c"                   ask  h1 "$(jbash 'bash -c "faber/scripts/autonomy.sh start --by owner"')"
caso "lib/autonomy.py start direto"                    ask  h1 "$(jbash 'python3 faber/scripts/lib/autonomy.py . start owner')"
for a in check status stop; do caso "autonomy.sh $a livre" pass h1 "$(jbash "faber/scripts/autonomy.sh $a")"; done
caso "commit que cita autonomy.sh start"               pass h1 "$(jbash 'git commit -m "docs: autonomy.sh start explicado"')"
caso "gravar a ativação pelo shell"                    deny h1 "$(jbash 'echo {} > .git/faber-autonomy.json')"
caso "gravar a ativação por python"                    deny h1 "$(jbash "python3 -c \"open('.git/faber-autonomy.json','w')\"")"
caso "apagar a ativação à mão"                         deny h1 "$(jbash 'rm .git/faber-autonomy.json')"
caso "gravar a ativação pelo Write"                    deny h2 "$(jedit '.git/faber-autonomy.json')"
echo "== G1 por contrato: o script confere, o H1 não pergunta =="
C='faber/scripts/gate-set.sh TASK-1 G1 approved --by contract --delivery V1'
caso "G1 --by contract"                                pass h1 "$(jbash "$C")"
caso "G1 --by contract e transição"                    pass h1 "$(jbash "$C && faber/scripts/transition.sh TASK-1 in-development")"
caso "G1 --by owner segue ask"                         ask  h1 "$(jbash 'faber/scripts/gate-set.sh TASK-1 G1 approved --by owner')"
caso "contrato junto com o do owner: ask"              ask  h1 "$(jbash "$C; faber/scripts/gate-set.sh TASK-2 G1 approved --by owner")"
caso "--by repetido: ask"                              ask  h1 "$(jbash "$C --by owner")"
caso "--by em variável: ask"                           ask  h1 "$(jbash 'B=contract; faber/scripts/gate-set.sh TASK-1 G1 approved --by $B')"
caso "G6 --by contract segue ask"                      ask  h1 "$(jbash 'faber/scripts/gate-set.sh TASK-1 G6 approved --by contract')"

liga() { printf '{"hash":"x","contract":{"environment":%s}}' "$1" > "$SB/.git/faber-autonomy.json"; }
echo "== Modo ligado, máquina remota dedicada =="
liga '{"kind":"remote","ssh_alias":"lab","workdir":"/srv/app","dedicated":true}'
while IFS= read -r c; do caso "dedicada: $c" pass h1 "$(jbash "$c")"; done <<'EOF'
ssh lab uptime
ssh -o BatchMode=yes -p 2222 lab "cd /srv/app && docker compose up -d"
ssh lab "rm -rf /srv/outra-coisa"
ssh -tt lab
ssh -L 3000:localhost:3000 -N lab
scp a.txt lab:/srv/app/
scp -r lab:/srv/app/log ./log
rsync -avz -e ssh --exclude node_modules ./ lab:/srv/app/
rsync -az -e "ssh -p 2222" ./ lab:/srv/app/
rsync -a src/ dst/
docker --context lab ps
docker -H ssh://lab compose up -d
DOCKER_HOST=ssh://lab docker ps
docker compose up -d
docker --context default ps
docker context ls
docker run -e X=1 -H nome imagem
brew install ssh rsync
git commit -m "docs: ssh prod não é usado"
grep -rn ssh docs
faber/scripts/evidence.sh TASK-1 smoke -- ssh lab uptime
EOF
while IFS= read -r c; do caso "outra máquina: $c" deny h1 "$(jbash "$c")"; done <<'EOF'
ssh prod uptime
ssh root@lab uptime
ssh 10.0.0.5 "rm -rf /"
ssh $H uptime
ssh -l root lab uptime
ssh -F /tmp/cfg lab uptime
ssh -J prod lab uptime
ssh -o HostName=prod lab uptime
ssh -oProxyJump=prod lab uptime
ssh -L 5432:banco-prod:5432 lab
ssh -D 1080 lab
ssh lab ssh prod uptime
ssh lab "ssh prod uptime"
/usr/bin/ssh prod uptime
timeout 5 ssh prod uptime
bash -c "ssh prod uptime"
echo $(ssh prod uptime)
cat hosts | xargs ssh
cd /tmp && ssh prod uptime
scp a.txt prod:/srv/
scp prod:/etc/passwd lab:/srv/app/
scp a.txt root@lab:/srv/app/
rsync -az ./ prod:/srv/
rsync -az -e "ssh -J prod" ./ lab:/srv/app/
rsync -az ./ rsync://prod/mod
sftp prod
mosh lab
ssh-copy-id lab
docker --context prod ps
docker --context=prod ps
docker -H tcp://10.0.0.5:2375 ps
docker -Htcp://10.0.0.5:2375 ps
docker context use prod
docker context create lab2 --docker host=ssh://prod
DOCKER_HOST=ssh://prod docker ps
export DOCKER_HOST=ssh://prod; docker ps
faber/scripts/evidence.sh TASK-1 smoke -- ssh prod uptime
echo 'ssh prod uptime' | bash
echo "Host lab" >> ~/.ssh/config
echo x > faber/autonomy/contract.yaml
rm faber/autonomy/contract.yaml
EOF
while IFS= read -r c; do caso "main barrada com o modo ligado: $c" deny h1 "$(jbash "$c")"; done <<'EOF'
git push origin main
git push origin HEAD:main
git push origin develop:main
git push --force origin feature/TASK-1:refs/heads/main
git push --all origin
git checkout main && git merge develop
gh pr merge 12 --squash
gh api -X PUT repos/o/r/pulls/5/merge
gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc
EOF
while IFS= read -r c; do caso "merge-pr.sh passa (quem confere é ele): $c" pass h1 "$(jbash "$c")"; done <<'EOF'
faber/scripts/merge-pr.sh TASK-1
faber/scripts/merge-pr.sh TASK-1 --undo --reason "desfaz o merge na develop"
EOF
caso "merge-pr.sh não abre caminho para gh pr merge"   deny h1 "$(jbash 'faber/scripts/merge-pr.sh TASK-1 --check && gh pr merge 12 --merge')"
caso "workflow-unlock com o modo ligado: deny"         deny h1 "$(jbash 'faber/scripts/workflow-unlock.sh TASK-1 --by owner')"
caso "H2: contrato ativo"                              deny h2 "$(jedit 'faber/autonomy/contract.yaml')"
caso "H2: ~/.ssh/config"                               deny h2 "$(jedit '/Users/x/.ssh/config')"
MODO=""
caso "restrição vale fora do bypass"                   deny h1 "$(jbash 'ssh prod uptime')"
caso "sessão em outra pasta, projeto ligado"           deny - "$(cd / && CLAUDE_PROJECT_DIR="$SB" res h1 '{"tool_name":"Bash","tool_input":{"command":"ssh prod uptime"},"cwd":"/"}')"
echo "== Modo ligado, máquina compartilhada =="
MODO="bypassPermissions"
liga '{"kind":"remote","ssh_alias":"lab","workdir":"/srv/app","dedicated":false}'
while IFS= read -r c; do caso "compartilhada: $c" pass h1 "$(jbash "$c")"; done <<'EOF'
ssh lab uptime
ssh lab "cd /srv/app && rm -rf dist && docker compose down -v"
ssh lab rm -rf /srv/app/dist
ssh lab "cat /var/log/syslog | tail"
scp a.txt lab:/srv/app/
scp lab:/var/log/x.log .
docker --context lab compose up -d
EOF
while IFS= read -r c; do caso "compartilhada, fora do projeto: $c" deny h1 "$(jbash "$c")"; done <<'EOF'
ssh lab "rm -rf /"
ssh lab rm -rf /srv/outro
ssh lab "cd /srv/app && rm -rf ../outro"
ssh lab "rm -rf dist"
ssh lab "cd /srv/app; rm -rf $HOME/x"
ssh lab "sudo rm -rf /srv/app"
ssh lab "sudo systemctl stop nginx"
ssh lab "echo x > /etc/hosts"
ssh lab "find / -name '*.log' -delete"
ssh lab "docker system prune -af"
ssh lab "docker rm -f banco-do-vizinho"
ssh lab "docker compose down -v"
ssh lab "bash -c 'rm -rf /srv/outro'"
scp a.txt lab:/etc/
rsync -az --delete ./ lab:/srv/
docker --context lab rm -f x
docker --context lab system prune
EOF
echo "== Modo ligado, só esta máquina =="
liga '{"kind":"this-machine","dedicated":false}'
caso "esta máquina: ssh nenhum"                        deny h1 "$(jbash 'ssh lab uptime')"
caso "esta máquina: docker local"                      pass h1 "$(jbash 'docker compose up -d')"
echo 'quebrado' > "$SB/.git/faber-autonomy.json"
caso "registro ilegível falha fechado"                 deny h1 "$(jbash 'ssh lab uptime')"
rm -f "$SB/.git/faber-autonomy.json"; MODO=""

echo "== H1 — comando longo decide sem estourar o tempo do hook =="
LONGO=$(python3 -c 'print("git commit -m x; " * 2000 + "git push --all")')
T0=$SECONDS
caso "2000 commits + git push --all (34 KB)"           deny h1 "$(jbash "$LONGO")"
if [ $((SECONDS - T0)) -lt 30 ]; then PASS=$((PASS+1)); echo "OK     comando de 34 KB em $((SECONDS - T0)) s (< 30 s)";
else FAIL=$((FAIL+1)); echo "FALHOU comando de 34 KB em $((SECONDS - T0)) s (>= 30 s)"; fi

echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
