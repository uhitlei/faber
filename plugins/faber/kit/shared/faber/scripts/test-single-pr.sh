#!/bin/bash
# =============================================================================
# test-single-pr.sh — uma PR por demanda: effective-state.sh (e --all), open-pr.sh,
# close-task.sh (recusas: PR aberta, base, fork, merge fora do trunk, squash; smoke),
# gate-set.sh e transition.sh em done derivado, worktree.sh clean --check, e o
# caminho FABER_GH=off com e sem remoto.
# Hermético: tudo em mktemp -d, remoto bare local, `gh` simulado no PATH
# (grava as chamadas; subcomando fora da lista sai 99), GH_TOKEN/GITHUB_TOKEN
# desexportados. Nunca toca o GitHub real nem a branch real.
# Uso: bash faber/scripts/test-single-pr.sh   Exit: 0 tudo ok · 1 alguma falha
# =============================================================================
set -u
unset GH_TOKEN GITHUB_TOKEN
SRC="$(cd "$(dirname "$0")" && pwd)"
SB=$(mktemp -d) || exit 1
trap 'rm -rf "$SB"' EXIT
SB=$(cd "$SB" && pwd -P)
R="$SB/repo"; WT="$R/.claude/worktrees/TASK-7"

# ── sandbox: remoto bare + repo em develop com a fábrica ───────────────────
git init -q --bare "$SB/origin.git"
mkdir -p "$R/faber/scripts/lib" "$R/faber/templates" "$R/faber/config" "$R/faber/tasks"
cd "$R" || exit 1
git init -q -b develop; git config user.email t@t; git config user.name t
git remote add origin "$SB/origin.git"
case "$(git rev-parse --show-toplevel)" in ("$SB"/*) ;; (*) echo "ABORTA: sandbox fora do temp"; exit 1 ;; esac
for f in effective-state.sh open-pr.sh close-task.sh gate-check.sh gate-set.sh transition.sh worktree.sh evidence.sh diff-scan.sh; do
  cp "$SRC/$f" faber/scripts/
done
cp "$SRC/lib/config.sh" faber/scripts/lib/
printf '#!/bin/bash\necho "$*" >> "%s/board.log"\n' "$SB" > faber/scripts/board.sh
chmod +x faber/scripts/*.sh
sed -e 's/^  owner: .*/  owner: "owner"/' -e 's/^  approvers: .*/  approvers: ["owner", cto, gate-check]/' \
  "$SRC/../templates/state.template.yaml" > faber/templates/state.template.yaml
printf 'FABER_OWNER="owner"\nFABER_OWNER_NAME="Owner"\nFABER_TRUNK="develop"\nFABER_GH="on"\nFABER_GH_REPO="acme/demo"\nFABER_REFS_DENY="prod-ref"\n' \
  > faber/config/faber.env
echo ".claude/worktrees/" > .gitignore
git add -A; git commit -qm base; git push -qu origin develop

# ── gh simulado ─────────────────────────────────────────────────────────────
mkdir -p "$SB/bin" "$SB/gh"
export FAKE_GH_DIR="$SB/gh" FAKE_GH_ORIGIN="$SB/origin.git" PATH="$SB/bin:$PATH"
cat > "$SB/bin/gh" <<'PY'
#!/usr/bin/env python3
import json, os, subprocess, sys
D = os.environ["FAKE_GH_DIR"]; a = sys.argv[1:]
open(os.path.join(D, "calls.log"), "a").write(" ".join(a) + "\n")
def opt(k, padrao=None): return a[a.index(k) + 1] if k in a else padrao
def load(n, padrao):
    p = os.path.join(D, n)
    return json.load(open(p)) if os.path.exists(p) else padrao
def save(n, v): json.dump(v, open(os.path.join(D, n), "w"), ensure_ascii=False)
if a[:2] == ["pr", "list"]:
    prs = [p for p in load("prs.json", []) if p["headRefName"] == opt("--head")]
    if opt("--state", "open") == "open": prs = [p for p in prs if p["state"] == "OPEN"]
    if opt("--base"): prs = [p for p in prs if p["baseRefName"] == opt("--base")]
    if "--jq" not in a: print(json.dumps(prs))
    elif opt("--jq") == '.[0].url // ""': print(prs[0]["url"] if prs else "")
    else: sys.stderr.write("gh simulado: --jq não modelado: %s\n" % opt("--jq")); sys.exit(98)
elif a[:2] == ["pr", "create"]:
    prs = load("prs.json", []); head = opt("--head"); n = 100 + len(prs)
    tip = subprocess.run(["git", "ls-remote", os.environ["FAKE_GH_ORIGIN"], "refs/heads/" + head],
                         capture_output=True, text=True).stdout.split("\t")[0]
    url = "https://github.example/acme/demo/pull/%d" % n
    prs.append({"number": n, "state": "OPEN", "url": url, "headRefName": head, "baseRefName": opt("--base"),
                "isCrossRepository": False, "tipAtCreate": tip, "mergeCommit": None})
    save("prs.json", prs); print(url)
elif a[:2] == ["issue", "view"]:
    print(json.dumps(load("issue-%s.json" % a[2], {"state": "OPEN", "comments": []})))
elif a[:2] in (["issue", "comment"], ["issue", "close"]):
    i = load("issue-%s.json" % a[2], {"state": "OPEN", "comments": []})
    if a[1] == "comment": i["comments"].append({"body": open(opt("--body-file")).read()})
    else: i["state"] = "CLOSED"
    save("issue-%s.json" % a[2], i)
else:
    sys.stderr.write("gh simulado: subcomando proibido: %s\n" % " ".join(a)); sys.exit(99)
PY
chmod +x "$SB/bin/gh"

# ── helpers ─────────────────────────────────────────────────────────────────
PASS=0; FAIL=0
ok() {  # ok <nome> <comando de teste...>
  local nome="$1"; shift
  if "$@"; then PASS=$((PASS+1)); printf 'OK     %s\n' "$nome"
  else FAIL=$((FAIL+1)); printf 'FALHOU %s\n' "$nome"; printf '       └─ %s\n' "$(printf '%s' "$OUT" | tail -4 | tr '\n' ' ')"; fi
}
run() { OUT=$("$@" 2>&1); RC=$?; }   # run <cmd...> → OUT, RC
tem() { printf '%s' "$OUT" | grep -qF -- "$1"; }
state() {  # state <N> <estado> [json extra] → faber/tasks/TASK-N/state.yaml no cwd
  mkdir -p "faber/tasks/TASK-$1"
  python3 - "faber/tasks/TASK-$1/state.yaml" "$1" "$2" "${3:-}" <<'PY'
import json, sys, yaml
p, n, st, extra = sys.argv[1], int(sys.argv[2]), sys.argv[3], json.loads(sys.argv[4] or "{}")
nomes = ["ready-for-development", "technical-consensus", "developed", "code-review",
         "technical-validation", "my-review", "ready-for-pr", "merge", "done"]
g = {f"G{i+1}": {"name": x, "status": "pending", "approver": None, "at": None, "evidence": None, "note": None}
     for i, x in enumerate(nomes)}
for k, quem in (("G1", "owner"), ("G6", "owner"), ("G7", "cto")):
    g[k].update(status="approved", approver=quem, at="2026-12-18T10:00:00-03:00")
d = {"task": f"TASK-{n}", "issue": n, "title": "t", "type": "tech-debt", "branch": f"feature/TASK-{n}",
     "pr": None, "related_to": None, "state": st, "blocking": None,
     "created_at": "2026-12-18T09:00:00-03:00", "updated_at": "2026-12-18T10:00:00-03:00",
     "history": [], "gates": g, "invocations": []}
d.update(extra)
yaml.safe_dump(d, open(p, "w"), allow_unicode=True, sort_keys=False)
PY
}
merge_pr() {  # merge_pr <N>: merge commit no develop (o botão do GitHub) + PR MERGED no gh simulado
  git -C "$R" merge -q --no-ff "feature/TASK-$1" -m "Merge feature/TASK-$1" && git -C "$R" push -q origin develop || return 1
  python3 - "$SB/gh/prs.json" "$1" "$(git -C "$R" rev-parse HEAD)" <<'PY'
import json, sys
p, n, oid = sys.argv[1:4]
prs = json.load(open(p))
for pr in prs:
    if pr["headRefName"] == "feature/TASK-" + n and pr["state"] == "OPEN":
        pr.update(state="MERGED", mergeCommit={"oid": oid}, mergedAt="2026-12-18T15:00:00Z", mergedBy={"login": "owner"})
json.dump(prs, open(p, "w"))
PY
}
refs() {  # todas as refs (local + bare), menos as da branch que o clean apaga
  { git -C "$R" for-each-ref --format='%(refname) %(objectname)'
    git -C "$SB/origin.git" for-each-ref --format='origin %(refname) %(objectname)'; } | grep -v 'feature/TASK-7 '
}
n_prs() { python3 -c 'import json,sys; print(len([p for p in json.load(open(sys.argv[1])) if p["headRefName"] == sys.argv[2]]))' "$SB/gh/prs.json" "$1" 2>/dev/null || echo 0; }
n_comments() { python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["comments"]))' "$SB/gh/issue-$1.json" 2>/dev/null || echo 0; }
ES="faber/scripts/effective-state.sh"

# ── TASK-7 no worktree padrão, pronta para a PR ─────────────────────────────
git worktree add -q -b feature/TASK-7 "$WT" develop
cd "$WT" || exit 1
state 7 ready-for-pr; echo "corpo da PR" > faber/tasks/TASK-7/pr.md
git add -A; git commit -qm "feat(TASK-7): entrega"

run "$ES" TASK-7
ok "sem nada no trunk → estado declarado"           [ "$OUT" = "$(printf 'STATE=ready-for-pr\nDECLARED=ready-for-pr\nDERIVED=no')" ]
run "$ES" TASK-999
ok "demanda inexistente → exit 1"                   [ "$RC" -eq 1 ]
( cd "$R" && state 8 "done" && git add -A && git commit -qm "chore(TASK-8): done" && git push -q origin develop )
run "$ES" TASK-8
ok "done no trunk → STATE=done DERIVED=no"           [ "$OUT" = "$(printf 'STATE=done\nDECLARED=done\nDERIVED=no')" ]

# árvore suja não faz nada
H0=$(git rev-parse HEAD); echo x > sujo.txt
run bash faber/scripts/open-pr.sh TASK-7 --title "feat(x): y (TASK-7)" --no-docs "só scripts"
ok "árvore suja → exit 1"                           [ "$RC" -eq 1 ]
ok "árvore suja → sem commit, push nem PR"          [ "$(git rev-parse HEAD)" = "$H0" -a -z "$(git ls-remote origin refs/heads/feature/TASK-7)" -a "$(n_prs feature/TASK-7)" = 0 ]
rm -f sujo.txt

# cria a PR a partir de uma ponta já em pr-open
run bash faber/scripts/open-pr.sh TASK-7 --title "feat(x): y (TASK-7)" --no-docs "só scripts"
ok "open-pr.sh → exit 0 e PR="                      tem "PR=https://github.example/acme/demo/pull/100"
TIP=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["tipAtCreate"])' "$SB/gh/prs.json")
ok "a PR nasce de uma ponta em pr-open"             test "$(git show "$TIP:faber/tasks/TASK-7/state.yaml" | sed -n 's/^state: //p')" = pr-open
ok "--no-docs grava doc_sync no commit do pr-open" sh -c "git show '$TIP:faber/tasks/TASK-7/state.yaml' | grep -q 'reason: só scripts'"
ok "nenhum commit depois da criação da PR"          [ "$(git rev-parse HEAD)" = "$TIP" ]
run bash faber/scripts/open-pr.sh TASK-7 --title "feat(x): y (TASK-7)"
ok "reexecução → exit 0 sem duplicar a PR"          [ "$RC" -eq 0 -a "$(n_prs feature/TASK-7)" = 1 -a "$(git rev-parse HEAD)" = "$TIP" ]
run "$ES" TASK-7
ok "pr-open só na branch → STATE=pr-open DERIVED=no" [ "$OUT" = "$(printf 'STATE=pr-open\nDECLARED=pr-open\nDERIVED=no')" ]

# clean --check e close-task com a PR ainda aberta
cd "$R" || exit 1
run bash faber/scripts/worktree.sh clean TASK-7 --check
ok "clean --check antes do merge → exit 2, nada removido" [ "$RC" -eq 2 -a -d "$WT" ]
A=$(refs); B0=$(cat "$SB/board.log" 2>/dev/null)
run bash faber/scripts/close-task.sh TASK-7
ok "PR aberta → exit 2"                             [ "$RC" -eq 2 ]
ok "PR aberta → nada alterado"                      [ "$(refs)" = "$A" -a "$(n_comments 7)" = 0 -a "$(cat "$SB/board.log")" = "$B0" -a -d "$WT" ]

# merge (G8) — done derivado
merge_pr 7; git fetch -q origin
run "$ES" TASK-7
ok "pr-open no trunk → STATE=done DERIVED=yes"       tem "$(printf 'STATE=done\nDECLARED=pr-open\nDERIVED=yes')"
H1=$(git -C "$WT" rev-parse HEAD)
run sh -c "cd '$WT' && bash faber/scripts/gate-set.sh TASK-7 G8 approved --by owner"
ok "gate-set em done derivado → exit 1, sem commit" [ "$RC" -eq 1 -a "$(git -C "$WT" rev-parse HEAD)" = "$H1" ]
run sh -c "cd '$WT' && bash faber/scripts/transition.sh TASK-7 in-development --reason x"
ok "done derivado: transition.sh recusa (sair de done)"   [ "$RC" -eq 1 -a "$(git -C "$WT" rev-parse HEAD)" = "$H1" ]
ok "done derivado: … porque a PR já foi mergeada"          tem "a PR já foi mergeada"

# clean --check depois do merge
touch "$WT/sujo.txt"; run bash faber/scripts/worktree.sh clean TASK-7 --check
ok "clean --check: worktree sujo → exit 1"                [ "$RC" -eq 1 ]
rm -f "$WT/sujo.txt"
git -C "$WT" switch -q --detach; git worktree add -q "$SB/outro" feature/TASK-7
run bash faber/scripts/worktree.sh clean TASK-7 --check
ok "clean --check: branch em checkout fora do padrão → exit 1" [ "$RC" -eq 1 ]
ok "clean --check: a mensagem diz o que fazer"             tem "switch --detach"
git worktree remove "$SB/outro"; git -C "$WT" switch -q feature/TASK-7
run bash faber/scripts/worktree.sh clean TASK-7 --check
ok "clean --check: mergeada e limpa → exit 0, nada removido" [ "$RC" -eq 0 -a -d "$WT" ]
ok "clean --check: nada removido (branch local segue)"     git show-ref --verify --quiet refs/heads/feature/TASK-7

# mergeada mas o trunk fora de pr-open (TASK-9)
git worktree add -q -b feature/TASK-9 "$R/.claude/worktrees/TASK-9" develop
( cd "$R/.claude/worktrees/TASK-9" && state 9 ready-for-pr && git add -A && git commit -qm "feat(TASK-9): x" && git push -q origin feature/TASK-9 )
python3 - "$SB/gh/prs.json" <<'PY'
import json, sys
prs = json.load(open(sys.argv[1]))
prs.append({"number": 200, "state": "OPEN", "url": "u9", "headRefName": "feature/TASK-9", "baseRefName": "develop",
            "isCrossRepository": False, "mergeCommit": None})
json.dump(prs, open(sys.argv[1], "w"))
PY
merge_pr 9; git fetch -q origin
A=$(refs)
run bash faber/scripts/close-task.sh TASK-9
ok "mergeada com trunk fora de pr-open → exit 2"    [ "$RC" -eq 2 ]
ok "… com a instrução de reconciliar, nada alterado" sh -c "printf '%s' \"\$1\" | grep -q Reconciliar && [ \"\$2\" = \"\$3\" ] && [ ! -f '$SB/gh/issue-9.json' ]" _ "$OUT" "$A" "$(refs)"

# fecha
A=$(refs)
run bash faber/scripts/close-task.sh TASK-7
ok "close-task → exit 0"                            [ "$RC" -eq 0 ]
ok "comentário G8/G9 com o marcador"                grep -q '<!-- faber:close:TASK-7 -->' "$SB/gh/issue-7.json"
ok "G9 cita o doc_sync do trunk"                    grep -q 'não aplicável — só scripts' "$SB/gh/issue-7.json"
ok "issue fechada"                                  grep -q '"state": "CLOSED"' "$SB/gh/issue-7.json"
ok "board em done"                                  grep -qx 'move 7 done' "$SB/board.log"
ok "worktree e branch (local e remota) removidos"   [ ! -d "$WT" -a -z "$(git branch --list feature/TASK-7)" -a -z "$(git ls-remote origin refs/heads/feature/TASK-7)" ]
ok "nenhum commit novo (refs iguais)"               [ "$(refs)" = "$A" ]
C=$(wc -l < "$SB/gh/calls.log")
run bash faber/scripts/close-task.sh TASK-7
ok "2ª execução → exit 0"                           [ "$RC" -eq 0 ]
ok "2ª execução sem efeito novo no GitHub"           [ "$(n_comments 7)" = 1 -a -z "$(tail -n +"$((C+1))" "$SB/gh/calls.log" | grep -E '^issue (comment|close)')" ]

# ── recusas do close-task (PR inválida, squash) e do open-pr ──
pr_fake() {  # pr_fake <N> <base> <True|False: fork> <oid>: troca as PRs da branch por uma MERGED
  python3 - "$SB/gh/prs.json" "$@" <<'PY'
import json, sys
p, n, base, fork, oid = sys.argv[1:6]
prs = [x for x in json.load(open(p)) if x["headRefName"] != "feature/TASK-" + n]
prs.append({"number": 300 + int(n), "state": "MERGED", "url": "u" + n, "headRefName": "feature/TASK-" + n,
            "baseRefName": base, "isCrossRepository": fork == "True", "mergeCommit": {"oid": oid},
            "mergedAt": "2026-12-18T16:00:00Z", "mergedBy": {"login": "owner"}})
json.dump(prs, open(p, "w"))
PY
}
recusa() {  # recusa <N> <texto>: close-task → exit 2 com o texto, refs iguais, issue intocada, worktree segue
  git fetch -q origin; local antes; antes=$(refs)
  run bash faber/scripts/close-task.sh "TASK-$1"
  [ "$RC" -eq 2 ] && tem "$2" && [ "$(refs)" = "$antes" ] && [ ! -f "$SB/gh/issue-$1.json" ] \
    && [ -d "$R/.claude/worktrees/TASK-$1" ]
}
pronta() {  # pronta <N>: worktree padrão com a demanda em pr-open, branch publicada
  git worktree add -q -b "feature/TASK-$1" "$R/.claude/worktrees/TASK-$1" develop
  ( cd "$R/.claude/worktrees/TASK-$1" && state "$1" pr-open && git add -A && git commit -qm "feat(TASK-$1): x" \
      && git push -q origin "feature/TASK-$1" )
}
pronta 11
git merge -q --no-ff feature/TASK-11 -m "Merge feature/TASK-11" && git push -q origin develop
MC=$(git rev-parse HEAD); FORA=$(git commit-tree -p HEAD -m "fora do trunk" "HEAD^{tree}")
pr_fake 11 main False "$MC"
ok "PR MERGED com base ≠ develop → ignorada (exit 2, nada alterado)" recusa 11 "nenhuma PR"
pr_fake 11 develop True "$MC"
ok "PR MERGED de fork → ignorada (exit 2, nada alterado)"  recusa 11 "nenhuma PR"
pr_fake 11 develop False "$FORA"
ok "merge commit fora do trunk → recusa (exit 2, nada alterado)" recusa 11 "nenhuma PR"
pr_fake 11 develop False "$MC"
run bash faber/scripts/close-task.sh TASK-11
ok "controle — a mesma PR válida fecha (exit 0)"      [ "$RC" -eq 0 ]

pronta 12   # squash: o commit squash leva o pr-open ao trunk, mas a branch fica fora
git merge -q --squash feature/TASK-12 >/dev/null && git commit -qm "feat(TASK-12): x (#312)" && git push -q origin develop
pr_fake 12 develop False "$(git rev-parse HEAD)"
ok "squash → clean --check recusa, close-task exit 2, nada alterado" recusa 12 "a faxina não pode rodar"
ok "squash → nenhum comentário/fechamento na issue"   sh -c "! grep -E '^issue (comment|close) 12 ' '$SB/gh/calls.log'"

WT13="$R/.claude/worktrees/TASK-13"   # open-pr com o gate-check bloqueando (sem doc-writer nem --no-docs)
git worktree add -q -b feature/TASK-13 "$WT13" develop
( cd "$WT13" && state 13 ready-for-pr && echo "corpo" > faber/tasks/TASK-13/pr.md && git add -A && git commit -qm "feat(TASK-13): x" )
H13=$(git -C "$WT13" rev-parse HEAD)
run sh -c "cd '$WT13' && bash faber/scripts/open-pr.sh TASK-13 --title 'feat(x): y (TASK-13)'"
ok "open-pr com gate-check bloqueando → exit 1"        [ "$RC" -eq 1 ]
ok "… diz que falta a consolidação documental"         tem "falta a consolidação documental"
ok "… sem commit, push nem PR; árvore limpa"            [ "$(git -C "$WT13" rev-parse HEAD)" = "$H13" -a -z "$(git ls-remote origin refs/heads/feature/TASK-13)" -a "$(n_prs feature/TASK-13)" = 0 -a -z "$(git -C "$WT13" status --porcelain)" ]

# ref do trunk atrasada: o Owner mergeou (e o GitHub apagou a branch) sem fetch local
pronta 14
git clone -q "$SB/origin.git" "$SB/gh-clone" 2>/dev/null
( cd "$SB/gh-clone" && git config user.email t@t && git config user.name t && git switch -q develop \
    && git merge -q --no-ff origin/feature/TASK-14 -m "Merge feature/TASK-14" && git push -q origin develop && git push -q origin --delete feature/TASK-14 )
WT14="$R/.claude/worktrees/TASK-14"; ( cd "$WT14" && echo corpo > faber/tasks/TASK-14/pr.md && git add -A && git commit -qm "docs(TASK-14): pr.md" )
ok "trunk atrasado: antes do open-pr a ref local ainda não deriva" sh -c "cd '$WT14' && $ES TASK-14 | grep -qx DERIVED=no"
run sh -c "cd '$WT14' && bash faber/scripts/open-pr.sh TASK-14 --title 'feat(x): y (TASK-14)'"
ok "trunk atrasado: open-pr busca o trunk e recusa (já em done)" sh -c "[ '$RC' -eq 1 ] && printf '%s' \"\$1\" | grep -q 'já está em done'" _ "$OUT"
ok "trunk atrasado: … sem recriar a branch remota nem abrir PR" [ -z "$(git ls-remote origin refs/heads/feature/TASK-14)" -a "$(n_prs feature/TASK-14)" = 0 ]

# leitura em lote: --all = a leitura uma a uma
git merge -q --ff-only origin/develop; state 15 in-development; state 16 pr-open   # só no disco
UM=$(for p in $(git ls-tree --name-only origin/develop faber/tasks/ | sed -n 's#.*/TASK-##p' | cat - <(printf '15\n16\n') | sort -un); do
  printf 'TASK-%s %s\n' "$p" "$("$ES" "TASK-$p" | tr '\n' ' ' | sed 's/ $//')"; done)
run "$ES" --all
ok "--all = effective-state.sh de cada demanda"            [ "$RC" -eq 0 -a -n "$OUT" -a "$OUT" = "$UM" ]
ok "--all: derivado, declarado done e pr-open só local"    sh -c "printf '%s\n' \"\$1\" | grep -qx 'TASK-7 STATE=done DECLARED=pr-open DERIVED=yes' && printf '%s\n' \"\$1\" | grep -qx 'TASK-8 STATE=done DECLARED=done DERIVED=no' && printf '%s\n' \"\$1\" | grep -qx 'TASK-16 STATE=pr-open DECLARED=pr-open DERIVED=no'" _ "$OUT"
rm -rf faber/tasks/TASK-15 faber/tasks/TASK-16

# ── smoke pós-merge no close-task (FABER_CMD_SMOKE) ─────────────────────────
cfg() { printf '%s\n' "$1" >> "$R/faber/config/faber.env"; }   # a última atribuição vale
mergeada() {  # mergeada <N>: demanda mergeada no trunk, com a PR MERGED no gh simulado
  pronta "$1"; git merge -q --no-ff "feature/TASK-$1" -m "Merge feature/TASK-$1" && git push -q origin develop
  pr_fake "$1" develop False "$(git rev-parse HEAD)"
}
mergeada 17; cfg "FABER_CMD_SMOKE=\"echo x >> '$SB/smoke.log' | cat\""
run bash faber/scripts/close-task.sh TASK-17
ok "smoke verde: exit 0, 'smoke: ok' e linha no comentário" sh -c "[ '$RC' -eq 0 ] && printf '%s' \"\$1\" | grep -qx 'smoke: ok' && grep -q 'Smoke pós-merge:\*\* ok' '$SB/gh/issue-17.json'" _ "$OUT"
run bash faber/scripts/close-task.sh TASK-17
ok "smoke: reexecução não roda de novo"                    [ "$RC" -eq 0 -a "$(wc -l < "$SB/smoke.log" | tr -d ' ')" = 1 ]
mergeada 18; cfg 'FABER_CMD_SMOKE="echo servico-fora; exit 7"'
run bash faber/scripts/close-task.sh TASK-18
ok "smoke vermelho: avisa com a saída e fecha assim mesmo (exit 0)" sh -c "[ '$RC' -eq 0 ] && printf '%s' \"\$1\" | grep -q 'FALHOU (exit 7)' && printf '%s' \"\$1\" | grep -q servico-fora && printf '%s' \"\$1\" | grep -q 'AVISO: o smoke falhou'" _ "$OUT"
ok "smoke vermelho: no comentário, e a issue fechada"      sh -c "grep -q 'Smoke pós-merge:\*\* FALHOU (exit 7)' '$SB/gh/issue-18.json' && grep -q CLOSED '$SB/gh/issue-18.json'"
mergeada 19; cfg 'FABER_CMD_SMOKE=""'
run bash faber/scripts/close-task.sh TASK-19
ok "smoke vazio: nenhuma linha, nem no terminal nem na issue" sh -c "[ '$RC' -eq 0 ] && ! printf '%s' \"\$1\" | grep -qi smoke && ! grep -qi smoke '$SB/gh/issue-19.json'" _ "$OUT"
git checkout -q -- faber/config/faber.env

# ── FABER_GH=off: com e sem remoto, sem nenhuma chamada ao gh ────────────────
C=$(wc -l < "$SB/gh/calls.log")
sem_gh() {  # sem_gh <N> <dir>: demanda N pronta para a PR no worktree padrão do repositório <dir>
  git -C "$2" worktree add -q -b "feature/TASK-$1" "$2/.claude/worktrees/TASK-$1" develop
  ( cd "$2/.claude/worktrees/TASK-$1" && state "$1" ready-for-pr && echo corpo > "faber/tasks/TASK-$1/pr.md" \
      && git add -A && git commit -qm "feat(TASK-$1): x" )
}
abre() { run sh -c "cd '$2/.claude/worktrees/TASK-$1' && bash faber/scripts/open-pr.sh TASK-$1 --title 'feat(x): y (TASK-$1)' --no-docs 'só scripts'"; }
cfg 'FABER_GH="off"'; git commit -qam "config: sem GitHub"; git push -q origin develop
sem_gh 20 "$R"; abre 20 "$R"
ok "GH=off: open-pr publica em pr-open e devolve PR=manual" sh -c "[ '$RC' -eq 0 ] && printf '%s\n' \"\$1\" | grep -qx PR=manual && git show origin/feature/TASK-20:faber/tasks/TASK-20/state.yaml | grep -qx 'state: pr-open'" _ "$OUT"
run bash faber/scripts/close-task.sh TASK-20
ok "GH=off: close-task antes do merge → exit 2, nada removido" [ "$RC" -eq 2 -a -d "$R/.claude/worktrees/TASK-20" ]
git merge -q --no-ff feature/TASK-20 -m "Merge feature/TASK-20" && git push -q origin develop; A=$(refs | grep -v 'feature/TASK-20 ')
cfg 'FABER_CMD_SMOKE="true"'; run bash faber/scripts/close-task.sh TASK-20; git checkout -q -- faber/config/faber.env
ok "GH=off: close-task fecha, roda o smoke e limpa, sem commit" sh -c "[ '$RC' -eq 0 ] && printf '%s' \"\$1\" | grep -qx 'smoke: ok' && [ ! -d '$R/.claude/worktrees/TASK-20' ] && [ \"\$2\" = \"\$3\" ]" _ "$OUT" "$A" "$(refs)"
L="$SB/local"; git clone -q "$SB/origin.git" "$L" 2>/dev/null; cd "$L" || exit 1
git switch -q develop; git config user.email t@t; git config user.name t; git remote remove origin
sem_gh 21 "$L"; abre 21 "$L"
ok "GH=off sem remoto: open-pr registra pr-open e devolve PR=manual" sh -c "[ '$RC' -eq 0 ] && printf '%s\n' \"\$1\" | grep -qx PR=manual && git show feature/TASK-21:faber/tasks/TASK-21/state.yaml | grep -qx 'state: pr-open'" _ "$OUT"
git merge -q --no-ff feature/TASK-21 -m "Merge feature/TASK-21"
run bash faber/scripts/close-task.sh TASK-21
ok "GH=off sem remoto: done derivado do trunk local, close-task limpa" [ "$RC" -eq 0 -a ! -d "$L/.claude/worktrees/TASK-21" -a -z "$(git branch --list feature/TASK-21)" ]
cd "$R" || exit 1
ok "GH=off: nenhuma chamada ao gh"                         [ "$(wc -l < "$SB/gh/calls.log")" = "$C" ]

ok "nunca chamou subcomando proibido (merge/close de PR)" sh -c "! grep -E '^pr (merge|close)' '$SB/gh/calls.log'"

echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
