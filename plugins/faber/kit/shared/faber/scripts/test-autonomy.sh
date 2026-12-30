#!/bin/bash
# =============================================================================
# test-autonomy.sh — contrato de autonomia (ARQUITETURA §24): o que o autonomy.sh
# check/start recusa, o que o start grava, o G1 por contrato no gate-set.sh e no
# gate-check.sh, e o merge automático no trunk com a volta (merge-pr.sh).
# Hermético: tudo em mktemp -d; `gh` e `ssh` simulados no PATH.
# Uso: bash faber/scripts/test-autonomy.sh [contrato|recusas|merge]
#      sem argumento, as três partes rodam ao mesmo tempo, cada uma no seu sandbox.
# Exit: 0 tudo ok · 1 alguma falha
# =============================================================================
set -u
unset GH_TOKEN GITHUB_TOKEN
SRC="$(cd "$(dirname "$0")" && pwd)"
SB=$(mktemp -d) || exit 1
PARTE="${1:-}"
if [ -z "$PARTE" ]; then
  trap 'rm -rf "$SB"' EXIT
  for p in contrato recusas merge; do bash "$SRC/test-autonomy.sh" "$p" > "$SB/$p" 2>&1 & done; wait
  # parte que morreu no meio não imprime RESULTADO: conta como falha
  for p in contrato recusas merge; do grep -v '^RESULTADO:' "$SB/$p"; grep -q '^RESULTADO:' "$SB/$p" || echo "RESULTADO: 0 ok, 1 falha(s)." >> "$SB/$p"; done
  sed -n 's/^RESULTADO: \([0-9]*\) ok, \([0-9]*\) falha.*/\1 \2/p' "$SB/contrato" "$SB/recusas" "$SB/merge" \
    | awk '{ o += $1; f += $2 } END { printf "RESULTADO: %d ok, %d falha(s).\n", o, f; exit f > 0 }'
  exit $?
fi
trap 'rm -rf "$SB"' EXIT
SB=$(cd "$SB" && pwd -P)
R="$SB/repo"; ENVF="faber/config/faber.env"; CT="faber/autonomy/contract.yaml"
mkdir -p "$SB/bin" "$R/faber/scripts" "$R/faber/config" "$R/faber/templates" "$R/faber/autonomy" "$R/faber/tasks/TASK-1" "$R/faber/bootstrap/requirements/speckit"
cd "$R" || exit 1
git init -q -b faber/autonomy; git config user.email t@t; git config user.name t
case "$(git rev-parse --show-toplevel)" in ("$SB"/*) ;; (*) echo "ABORTA: sandbox fora do temp"; exit 1 ;; esac
cp "$SRC"/*.sh "$SRC"/*.py faber/scripts/; cp -R "$SRC/lib" faber/scripts/lib
sed -e 's/^  owner: .*/  owner: "owner"/' -e 's/^  approvers: .*/  approvers: ["owner", cto, gate-check]/' "$SRC/../templates/state.template.yaml" > faber/templates/state.template.yaml
cat > "$ENVF" <<'E'
FABER_OWNER="owner"
FABER_TRUNK="develop"   # integração
FABER_MAIN="main"
FABER_GH="on"
FABER_GH_REPO="acme/demo"
FABER_CMD_TEST="npm test -- --run"   # testes
E
# gh: falha sempre (o modo não depende dele para ligar); ssh: só o alias lab responde
printf '#!/bin/bash\nexit 1\n' > "$SB/bin/gh"
printf '#!/bin/bash\necho "$*" >> "%s/ssh.log"\ncase "$*" in *" lab "*) exit 0 ;; *) echo "sem rota" >&2; exit 255 ;; esac\n' "$SB" > "$SB/bin/ssh"
chmod +x "$SB/bin/gh" "$SB/bin/ssh"; export PATH="$SB/bin:$PATH"

# pacote de requisitos completo e selado
python3 - <<'PY'
import sys, yaml
from pathlib import Path
sys.path.insert(0, "faber/scripts/lib")
from requirements import CRITERIA, seal, sha
b = Path("faber/bootstrap"); r = b / "requirements"
(b / "notes.txt").write_text("Decisão: exportar relatório em CSV.\n")
docs = {
 "sources": {"schema_version": 1, "sources": [{"id": "SRC-001", "kind": "notes", "path": "notes.txt", "sha256": sha(b / "notes.txt"), "required": True, "coverage": "full"}]},
 "evidence": {"schema_version": 1, "evidence": [{"id": "EV-001", "source": "SRC-001", "locator": "linha 1", "quote": "exportar relatório em CSV", "kind": "decision"}]},
 "model": {"schema_version": 1, "revision": 1, "requirements": [{"id": "REQ-001", "type": "functional", "statement": "Exportar CSV.", "status": "validated", "evidence": ["EV-001"], "dependencies": [], "acceptance_criteria": [{"id": "AC-001", "statement": "Uma linha por registro."}]}], "questions": [], "conflicts": [], "assumptions": []},
 "assessment": {"schema_version": 1, "checks": {k: {"status": "verified", "reason": "Fixture sintética.", "evidence": ["EV-001"]} for k in CRITERIA}}}
for k, d in docs.items(): (r / f"{k}.yaml").write_text(yaml.safe_dump(d, allow_unicode=True))
for n in ("BRD.md", "PRD.md", "speckit/spec.md"): (r / n).write_text("# Fixture\nREQ-001 — CSV.\n")
seal(b)
s = yaml.safe_load(open("faber/templates/state.template.yaml"))
s.pop("_schema")
s.update(task="TASK-1", type="feature", state="ready-for-dev")
yaml.safe_dump(s, open("faber/tasks/TASK-1/state.yaml", "w"), allow_unicode=True, sort_keys=False)
PY
printf "__pycache__/\n" > .gitignore; git add -A; git commit -qm base
SELO=$(python3 -c 'import sys; sys.path.insert(0,"faber/scripts/lib"); from autonomy import sealed; print(sealed("."))')
contrato() {  # contrato [<caminho.pontilhado>=<valor yaml>]... ; valor vazio remove a chave
  SELO="$SELO" python3 - "$@" <<'PY'
import os, sys, yaml
c = {"version": 1, "scope": {"requirements_hash": os.environ["SELO"], "deliveries": ["V1", "V2"], "out_of_scope": []},
     "screens": "free", "owner_login": "owner-gh", "merge": {"into": "develop", "trunk_deploys_to": "none"},
     "environment": {"kind": "remote", "ssh_alias": "lab", "workdir": "/srv/app", "dedicated": True, "validate_at": "http://lab.test"},
     "services": [{"name": "Pagamento", "secrets": ["PAY_KEY"]}],
     "tests": {k: {"status": "required"} for k in ("unit", "e2e", "security", "database", "connection")},
     "limits": {"max_failures_in_a_row": 3, "spike_timebox_minutes": 60}, "config": {"FABER_CMD_TEST": "npm test"}}
c["tests"]["load"] = {"status": "na", "reason": "uso interno"}
for a in sys.argv[1:]:
    k, v = a.split("=", 1); alvo = c; *meio, fim = k.split(".")
    for m in meio: alvo = alvo[m]
    if v: alvo[fim] = yaml.safe_load(v)
    else: alvo.pop(fim, None)
yaml.safe_dump(c, open("faber/autonomy/contract.yaml", "w"), allow_unicode=True, sort_keys=False)
PY
}

PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); echo "OK     $1"; }
nok() { FAIL=$((FAIL+1)); echo "FALHOU $1"; printf '%s\n' "$OUT" | sed 's/^/         /'; }
t() {  # t <nome> <exit esperado> <trecho da saída> <comando...>
  local nome="$1" rc="$2" trecho="$3" got; shift 3
  OUT=$("$@" 2>&1); got=$?
  if [ "$got" -eq "$rc" ] && printf '%s\n' "$OUT" | grep -qF -- "$trecho"; then ok "$nome"; else OUT="(exit $got) $OUT"; nok "$nome"; fi
}
A=faber/scripts/autonomy.sh
recusa() { local n="$1" m="$2"; shift 2; contrato "$@"; t "recusa: $n" 1 "$m" "$A" check; }
com_env() { local n="$1" m="$2"; cp "$ENVF" "$SB/env"; echo "$3" >> "$ENVF"; t "recusa: $n" 1 "$m" "$A" check; cp "$SB/env" "$ENVF"; }

if [ "$PARTE" = contrato ]; then
echo "== check =="
t "sem contrato" 1 "contract.template.yaml" "$A" check
cp "$SRC/../templates/contract.template.yaml" "$CT"
t "modelo sem preencher não passa" 1 "environment.kind" "$A" check
contrato; t "contrato completo" 0 "OK: contrato pronto" "$A" check
t "ambiente sondado por ssh" 0 "BatchMode=yes" cat "$SB/ssh.log"
recusa "teste sem definição"        "tests: exatamente"          tests.e2e=
recusa "teste dispensado sem motivo" "tests.load: na exige reason" 'tests.load={status: na}'
recusa "carga sem meta"             "tests.load: required exige" 'tests.load={status: required}'
recusa "sem entregas"               "scope.deliveries"           'scope.deliveries=[]'
recusa "telas por decidir"          "screens:"                   'screens="{{provided}}"'
recusa "merge na produção"          "merge.into"                 merge.into=main
recusa "trunk publica em produção"  "trunk_deploys_to"           merge.trunk_deploys_to=production
recusa "merge automático sem sim ou não" "merge.automatic"       'merge.automatic="{{true}}"'
recusa "IP em vez de alias"         "ssh_alias"                  environment.ssh_alias=10.0.0.5
recusa "opção no lugar do alias"    "ssh_alias"                  'environment.ssh_alias="-oProxyCommand=x"'
recusa "workdir na raiz"            "workdir"                    environment.workdir=/
recusa "workdir com .."             "workdir"                    environment.workdir=/srv/..
recusa "dedicada sem confirmar"     "dedicated"                  environment.dedicated=
recusa "esta máquina nunca é dedicada" "dedicated é false"       'environment={kind: this-machine, dedicated: true, validate_at: x}'
recusa "ambiente inacessível"       "não consegui escrever"      environment.ssh_alias=outra
recusa "valor de segredo"           "segredo só por nome"        'services=[{name: P, secrets: [valor-secreto-123]}]'
recusa "config troca o owner"       "config.FABER_OWNER"         'config={FABER_OWNER: x}'
recusa "config com substituição"    "config.FABER_CMD_TEST"      'config={FABER_CMD_TEST: "$(id)"}'
recusa "chave desconhecida"         "extra: chave fora"          extra=1
recusa "selo de outra versão"       "scope.requirements_hash"    scope.requirements_hash=abc
contrato
com_env "passo a passo" "step-by-step" 'FABER_INTERACTION="step-by-step"'
com_env "sem GitHub" "FABER_GH=off" 'FABER_GH="off"'
com_env "trunk = main" "mesma branch" 'FABER_MAIN="develop"'
t "main sem proteção no GitHub não impede" 0 "OK:" "$A" check
M=faber/bootstrap/requirements/model.yaml; cp "$M" "$SB/model"
sed 's/^questions: .*/questions: [{id: Q-1, statement: "Cor do botão?", severity: low, status: open}]/' "$SB/model" > "$M"
t "recusa: pergunta aberta, mesmo de baixa prioridade" 1 "Q-1 em aberto" "$A" check
cp "$SB/model" "$M"

echo "== start =="
G1C="faber/scripts/gate-set.sh TASK-1 G1 approved --by contract"
t "G1 por contrato com o modo desligado" 1 "desligado" $G1C --delivery V1
t "start por quem não é o owner" 1 "é do Owner" "$A" start --by cto
t "start sem --by" 1 "uso:" "$A" start
git checkout -q -b develop
t "start na develop com mudança a commitar" 1 "branch é 'develop'" "$A" start --by owner
t "start recusado não mexe no faber.env" 0 "npm test -- --run" cat "$ENVF"
t "recusado: continua desligado" 0 "AUTONOMY=off" "$A" status
git checkout -q -b faber/autonomia
t "start" 0 "modo autônomo LIGADO" "$A" start --by owner
t "status ligado" 0 "AUTONOMY=on" "$A" status
t "faber.env ajustado, comentário mantido" 0 'FABER_CMD_TEST="npm test"   # testes' cat "$ENVF"
t "contrato e faber.env commitados" 0 "$CT" git show --name-only --format= HEAD
t "ativação fora do git" 0 "" test -f .git/faber-autonomy.json

echo "== G1 por contrato =="
t "sem --delivery" 1 "não está no contrato" $G1C
t "entrega fora do contrato" 1 "não está no contrato" $G1C --delivery V9
t "sem spec.md" 1 "não cita nenhum REQ" $G1C --delivery V1
echo "Atende REQ-001 e REQ-999." > faber/tasks/TASK-1/spec.md
t "spec cita requisito que o Owner não aprovou" 1 "REQ-999" $G1C --delivery V1
echo "Atende REQ-001." > faber/tasks/TASK-1/spec.md
t "G6 por contrato" 1 "só aprova o G1" faber/scripts/gate-set.sh TASK-1 G6 approved --by contract
t "G1 pelo cto segue recusado" 1 "" faber/scripts/gate-set.sh TASK-1 G1 approved --by cto
t "G1 por contrato" 0 "" $G1C --delivery V1
ST=faber/tasks/TASK-1/state.yaml
t "gate guarda o hash do contrato" 0 "$(python3 -c 'import json; print(json.load(open(".git/faber-autonomy.json"))["hash"])')" grep contract_hash "$ST"
aceita_g1() { ! faber/scripts/gate-check.sh TASK-1 in-development 2>&1 | grep 'BLOQUEIO.*G1'; }
t "gate-check aceita o G1 por contrato" 0 "" aceita_g1
cp "$ST" "$SB/st"; grep -v contract_hash "$SB/st" > "$ST"
t "gate-check recusa contract sem hash" 1 "sem contract_hash" faber/scripts/gate-check.sh TASK-1 in-development
muda() { python3 - "$SB/st" "$ST" "$1" <<'PY'
import sys, yaml
s = yaml.safe_load(open(sys.argv[1])); exec(sys.argv[3])
yaml.safe_dump(s, open(sys.argv[2], "w"), allow_unicode=True, sort_keys=False)
PY
}
muda 's["gates"]["G6"].update(status="approved", approver="contract", contract_hash="a" * 64, delivery="V1")'
t "gate-check recusa G6 por contract" 1 "AUTOAPROVAÇÃO" faber/scripts/gate-check.sh TASK-1 in-development
muda 's["history"] = [{"from_state": "code-review", "to_state": "in-development", "at": "2026-01-01T00:00:00Z"} for _ in "ab"]'
t "depois de 2 voltas da revisão, só o Owner" 1 "só o Owner aprova" $G1C --delivery V1
cp "$SB/st" "$ST"
faber/scripts/gate-set.sh TASK-1 G1 approved --by owner > /dev/null
t "G1 do owner não herda o hash do contrato" 1 "" grep contract_hash "$ST"

echo "== o contrato deixa de valer =="
PRD=faber/bootstrap/requirements/PRD.md; cp "$PRD" "$SB/prd"; cp "$CT" "$SB/ct"
echo "# mexido" >> "$CT"
t "contrato editado" 1 "o contrato mudou" $G1C --delivery V1
t "status mostra inválido" 0 "AUTONOMY=invalid" "$A" status
cp "$SB/ct" "$CT"; echo "REQ-001 e mais" >> "$PRD"
t "requisitos editados" 1 "mudaram" $G1C --delivery V1
cp "$SB/prd" "$PRD"
t "de volta ao original, vale" 0 "" $G1C --delivery V1
mv "$CT" "$SB/fora"; t "árvore sem o contrato" 1 "não tem $CT" $G1C --delivery V1; mv "$SB/fora" "$CT"
git add -A; git commit -qm tudo; git worktree add -q "$SB/wt" -b feature/TASK-1
t "vale nos outros worktrees" 0 "AUTONOMY=on" "$SB/wt/$A" status
t "stop" 0 "DESLIGADO" "$SB/wt/$A" stop
t "stop desliga em todos" 0 "AUTONOMY=off" "$A" status
t "G1 por contrato depois do stop" 1 "desligado" $G1C --delivery V1
else   # recusas | merge: o mesmo ponto de partida
export SB
cat > "$SB/bin/gh" <<'PY'
#!/usr/bin/env python3
# gh simulado: PRs em prs.json; `pr merge` faz o merge commit no remoto, como o GitHub
import json, os, subprocess, sys
D = os.environ["SB"]; a = sys.argv[1:]; P = os.path.join(D, "prs.json")
open(os.path.join(D, "gh.log"), "a").write(" ".join(a).replace("\n", " ") + "\n")
opt = lambda k, d=None: a[a.index(k) + 1] if k in a else d
ps = json.load(open(P)) if os.path.exists(P) else []
def save(): json.dump(ps, open(P, "w"))
def g(*x): return subprocess.run(["git", "-C", os.path.join(D, "hub"), "-c", "user.name=gh", "-c", "user.email=g@h", *x], check=True, capture_output=True, text=True).stdout.strip()
if a[:2] == ["pr", "list"]:
    est = opt("--state", "open").upper()
    print(json.dumps([p for p in ps if p["headRefName"] == opt("--head") and est in ("ALL", p["state"])]))
elif a[:2] == ["pr", "create"]:
    ps.append({"number": 100 + len(ps), "url": "u/%d" % (100 + len(ps)), "state": "OPEN", "headRefName": opt("--head"), "baseRefName": opt("--base"), "body": opt("--body")}); save(); print(ps[-1]["url"])
elif a[:2] == ["pr", "merge"]:
    p = next(p for p in ps if str(p["number"]) == a[2])
    if "--merge" not in a or "--admin" in a or opt("--match-head-commit") != p["headRefOid"]: sys.exit("recusado")
    g("fetch", "-q", "origin"); g("checkout", "-q", "-B", "t", "origin/" + p["baseRefName"])
    g("merge", "-q", "--no-ff", p["headRefOid"], "-m", "Merge PR", "-m", opt("--body")); g("push", "-q", "origin", "t:" + p["baseRefName"])
    p.update(state="MERGED", mergeCommit={"oid": g("rev-parse", "HEAD")}, mergedAt="2026-12-30T12:00:00Z", mergedBy={"login": "owner-gh"}); save()
elif a[:2] == ["issue", "view"]:
    print(json.dumps({"state": "OPEN", "comments": []}))
elif a[:2] == ["issue", "comment"]:
    open(os.path.join(D, "issue.md"), "w").write(open(opt("--body-file")).read())
elif a[:2] != ["issue", "close"]: sys.exit("gh simulado: não modelado: " + " ".join(a))
PY
printf '#!/bin/bash\nexit 0\n' > faber/scripts/board.sh; echo ".claude/worktrees/" >> .gitignore
git checkout -q -b autonomia2; contrato merge.automatic=true
git add -A; git commit -qm "contrato com merge automático"; "$A" start --by owner > "$SB/start.log"
[ "$PARTE" = merge ] || {
t "resumo do contrato diz para onde o merge vai" 0 "automático em develop; produção, sempre o Owner" cat "$SB/start.log"
t "template pergunta o merge automático" 0 "automatic:" cat "$SRC/../templates/contract.template.yaml"
}
mkdir -p db/migrations; echo v1 > app.txt; git add -A; git commit -qm app; git checkout -q -b develop
git init -q --bare "$SB/origin.git"; git remote add origin "$SB/origin.git"; git push -q origin develop develop:main
git clone -q "$SB/origin.git" "$SB/hub" 2>/dev/null
HASH=$(python3 -c 'import json; print(json.load(open(".git/faber-autonomy.json"))["hash"])')
MP=faber/scripts/merge-pr.sh
pr() {  # pr <N> <campo>=<valor json>...: PR aberta de feature/TASK-N com CI verde
  python3 - "$SB/prs.json" "$(git rev-parse "feature/TASK-$1")" "$@" <<'PY'
import json, os, sys
p, head, n, *campos = sys.argv[1:]
ps = [x for x in (json.load(open(p)) if os.path.exists(p) else []) if x["number"] != int(n)]
d = {"number": int(n), "url": "u/" + n, "state": "OPEN", "isDraft": False, "headRefName": "feature/TASK-" + n, "baseRefName": "develop",
     "headRefOid": head, "isCrossRepository": False, "mergeable": "MERGEABLE", "mergeStateStatus": "CLEAN", "mergeCommit": None,
     "statusCheckRollup": [{"name": "ci", "status": "COMPLETED", "conclusion": "SUCCESS"}]}
d.update((k, json.loads(v)) for k, v in (c.split("=", 1) for c in campos))
json.dump(ps + [d], open(p, "w"))
PY
}
demanda() {  # demanda <N> [arquivo] [conteúdo]: worktree padrão, demanda em pr-open, branch publicada, PR aberta
  local w="$R/.claude/worktrees/TASK-$1"
  git fetch -q origin; git worktree add -q -b "feature/TASK-$1" "$w" origin/develop
  ( cd "$w" && mkdir -p "faber/tasks/TASK-$1/evidence" "$(dirname "${2:-app.txt}")" && printf '%s\n' "${3:-v$1}" > "${2:-app.txt}" && HASH="$HASH" python3 - "$1" <<'PY'
import os, sys, yaml
n = int(sys.argv[1]); s = yaml.safe_load(open("faber/templates/state.template.yaml")); s.pop("_schema")
s.update(task=f"TASK-{n}", issue=n, title="t", type="feature", branch=f"feature/TASK-{n}", state="pr-open", ui_impact=False,
         doc_sync={"status": "not-applicable", "reason": "teste"})
for g, quem in zip(("G1", "G2", "G3", "G4", "G5", "G6", "G7"), ("contract", "cto", "gate-check", "cto", "cto", "owner", "cto")):
    s["gates"][g].update(status="approved", approver=quem, at="2026-12-30T10:00:00-03:00", evidence="e")
s["gates"]["G1"].update(contract_hash=os.environ["HASH"], delivery="V1")
yaml.safe_dump(s, open(f"faber/tasks/TASK-{n}/state.yaml", "w"), allow_unicode=True, sort_keys=False)
PY
    git add -A && git commit -qm "feat(TASK-$1): x" && git push -q origin "feature/TASK-$1" )
  pr "$1"
}
no_estado() {  # no_estado <N> <código python sobre s>: muda o state.yaml na branch e republica
  ( cd "$R/.claude/worktrees/TASK-$1" && python3 - "faber/tasks/TASK-$1/state.yaml" "$2" <<'PY'
import sys, yaml
s = yaml.safe_load(open(sys.argv[1])); exec(sys.argv[2])
yaml.safe_dump(s, open(sys.argv[1], "w"), allow_unicode=True, sort_keys=False)
PY
    git commit -qam estado && git push -q origin "feature/TASK-$1" ); pr "$1"
}
remoto() { git ls-remote "$SB/origin.git" | grep -v "refs/heads/feature/"; }
barra() {  # barra <nome> <exit> <trecho> <N>: o merge para, e trunk, main e tags ficam iguais
  local antes; antes=$(remoto); : > "$SB/gh.log"
  t "$1" "$2" "$3" "$MP" "TASK-$4"
  [ "$(remoto)" = "$antes" ] && ! grep -q '^pr merge' "$SB/gh.log" || { OUT="o remoto mudou"; nok "$1: nada alterado"; }
}
demanda 2
if [ "$PARTE" = recusas ]; then
echo "== merge automático: recusas =="
t "--check aprova sem mergear" 0 "pode ser mergeada" "$MP" TASK-2 --check
"$A" stop > /dev/null;       barra "modo desligado" 1 "desligado" 2
contrato; git add -A; git commit -qm c; "$A" start --by owner > /dev/null
barra "contrato da versão anterior, sem merge.automatic" 1 "não autoriza merge automático" 2
git reset -q --hard HEAD~1; "$A" start --by owner > /dev/null
pr 2 'baseRefName="main"';   barra "base main" 1 "a base da PR é 'main'" 2
cp "$ENVF" "$SB/env"; echo 'FABER_TRUNK="main"' >> "$ENVF"
barra "trunk trocado para a produção" 1 "nunca à branch de produção" 2; cp "$SB/env" "$ENVF"
pr 2 isDraft=true;           barra "PR em rascunho" 1 "rascunho" 2
pr 2 isCrossRepository=true; barra "PR de fork" 1 "fork" 2
pr 2 'statusCheckRollup=[{"name": "ci", "status": "COMPLETED", "conclusion": "FAILURE"}, {"name": "b", "status": "IN_PROGRESS", "conclusion": ""}]'
barra "CI vermelho" 1 "CI vermelho: ci (FAILURE)" 2
pr 2 'statusCheckRollup=[{"name": "ci", "status": "IN_PROGRESS", "conclusion": ""}]'
barra "CI rodando" 3 "CI ainda rodando" 2
pr 2 'statusCheckRollup=[{"context": "ext", "state": "FAILURE"}]'
barra "CI externo vermelho" 1 "CI vermelho: ext" 2
pr 2 'statusCheckRollup=[{"name": "ci", "status": "COMPLETED", "conclusion": "SKIPPED"}]'
barra "CI só com verificação pulada" 1 "só puladas" 2
pr 2 'statusCheckRollup=[]'; barra "sem CI e sem log pós-integração" 1 "test-post-merge.log" 2
pr 2 'mergeable="CONFLICTING"'; barra "conflito" 1 "tem conflito" 2
pr 2 'mergeable="UNKNOWN"';  barra "GitHub ainda calculando" 3 "calculando" 2
pr 2 'mergeStateStatus="BLOCKED"'; barra "proteção de branch" 1 "proteção de develop" 2
pr 2 'headRefOid="'"$(git rev-parse develop)"'"'; barra "ponta diferente da PR" 3 "ponta da branch" 2
pr 2; t "de dentro do worktree da demanda" 1 "rode da raiz" sh -c "cd '$R/.claude/worktrees/TASK-2' && '$R/$MP' TASK-2"
no_estado 2 's["state"] = "validation"'; barra "estado antes de pr-open" 1 "não pr-open" 2
no_estado 2 's["state"] = "pr-open"; s["gates"]["G6"]["status"] = "pending"'; barra "G6 pendente" 1 "G6: pending" 2
no_estado 2 's["gates"]["G6"].update(status="approved", approver="cto")'; barra "G6 aprovado pelo agente" 1 "AUTOAPROVAÇÃO" 2
no_estado 2 's["gates"]["G6"].update(approver="owner"); s["gates"]["G1"]["contract_hash"] = "a" * 64'; barra "G1 de outro contrato" 1 "outro contrato" 2
HASH="$HASH" no_estado 2 'import os; s["gates"]["G1"]["contract_hash"] = os.environ["HASH"]'
for f in .github/workflows/x.yml .claude/settings.json faber/config/faber.env faber/tasks/TASK-1/spec.md; do
  n=$((${n:-29}+1)); demanda "$n" "$f" x; barra "diff toca $f" 1 "isso é do Owner: $f" "$n"
done
demanda 40 db/migrations/001.sql "create table t (id int);"; barra "migration sem rollback" 1 "sem plano de rollback: db/migrations/001.sql" 40

# sem CI no projeto: valem os logs pós-integração, só os do mesmo código
demanda 3 lib.txt; W3="$R/.claude/worktrees/TASK-3"
log3() { ( cd "$W3" || exit; for l in lint build test; do faber/scripts/evidence.sh TASK-3 "$l-post-merge" -- "$@"; done; git add -A; git commit -qm log; git push -q origin feature/TASK-3 ) > /dev/null 2>&1; pr 3 'statusCheckRollup=[]'; }
log3 true; t "sem CI, com o log verde deste código" 0 "pode ser mergeada" "$MP" TASK-3 --check
( cd "$W3" || exit; echo outra > lib.txt; git commit -qam mudou; git push -q origin feature/TASK-3 ); pr 3 'statusCheckRollup=[]'
barra "sem CI, log de outra versão do código" 1 "outra versão do código" 3
log3 false; barra "sem CI, log vermelho" 1 "exit code 1" 3
( cd "$W3" || exit; mkdir -p .circleci; echo x > .circleci/config.yml; git add -A; git commit -qm ci; git push -q origin feature/TASK-3 ); pr 3 'statusCheckRollup=[]'
barra "projeto com CI, verificação ainda não apareceu" 3 "nenhuma verificação apareceu" 3
else
echo "== merge automático no trunk =="
demanda 3 lib.txt

ANTES=$(git ls-remote origin refs/heads/develop | cut -f1); MAIN=$(git ls-remote origin refs/heads/main | cut -f1)
git push -q origin develop~1:refs/tags/faber/before-TASK-2     # sobra de uma tentativa que não mergeou
: > "$SB/gh.log"; t "merge com tudo verde" 0 "MARKER=faber/before-TASK-2" "$MP" TASK-2
TAG=$(git ls-remote origin refs/tags/faber/before-TASK-2 | cut -f1)
t "a tag marca o trunk de antes do merge" 0 "$ANTES" echo "$TAG"
t "merge no commit conferido, sem --admin" 0 "--merge --match-head-commit" grep '^pr merge' "$SB/gh.log"
t "a main não mudou" 0 "$MAIN" git ls-remote origin refs/heads/main
t "o código chegou ao trunk" 0 "v2" git show origin/develop:app.txt
t "a issue diz que foi o contrato, não a pessoa" 0 "mergeada por contrato (\`${HASH:0:12}\`" cat "$SB/issue.md"
t "worktree da demanda removido" 1 "" test -d "$R/.claude/worktrees/TASK-2"
: > "$SB/gh.log"; t "reexecutar fecha de novo sem mergear" 0 "MERGED=" "$MP" TASK-2
t "… nenhum segundo merge" 1 "" grep '^pr merge' "$SB/gh.log"
pr 3; barra "branch atrás do trunk" 1 "atrás de develop" 3

echo "== desfazer =="
demanda 5 outro.txt; "$MP" TASK-5 > /dev/null 2>&1
t "undo sem motivo" 1 "uso:" "$MP" TASK-2 --undo
t "undo de demanda não mergeada" 1 "não há PR de TASK-3" "$MP" TASK-3 --undo --reason x
TR=$(git ls-remote origin refs/heads/develop); "$A" stop > /dev/null
t "undo abre a PR, mesmo com o modo desligado" 0 "o merge desta PR é seu" "$MP" TASK-2 --undo --reason "quebrou a tela"
t "undo não mexe no trunk" 0 "$TR" git ls-remote origin refs/heads/develop
git fetch -q origin; RV=origin/revert/TASK-2
t "o código volta ao que a tag marca" 0 "$(git show "$TAG:app.txt")" git show "$RV:app.txt"
t "o que entrou depois fica" 0 "v5" git show "$RV:outro.txt"
t "o registro da demanda fica" 0 "state: pr-open" git show "$RV:faber/tasks/TASK-2/state.yaml"
t "… e só o código muda" 0 "app.txt" git diff --name-only origin/develop "$RV"
t "… um arquivo só" 0 "1" sh -c "git diff --name-only origin/develop $RV | wc -l"
t "undo de novo reusa a PR" 0 "PR=u/" "$MP" TASK-2 --undo --reason x
t "nenhum worktree temporário sobra" 1 "" sh -c "git worktree list | grep -v '$R'"
demanda 6 outro.txt conflito; python3 - "$SB/prs.json" "$SB" <<'PY'
import json, subprocess, sys
ps = json.load(open(sys.argv[1]))
subprocess.run(["gh", "pr", "merge", "6", "--merge", "--match-head-commit", next(p for p in ps if p["number"] == 6)["headRefOid"], "--body", "pelo Owner"], check=True)
PY
t "undo que conflita com o que veio depois" 1 "o revert conflita" "$MP" TASK-5 --undo --reason x
t "PR que o Owner mergeou não é do merge-pr.sh" 1 "já foi mergeada pelo Owner" "$MP" TASK-6
fi; fi

echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
