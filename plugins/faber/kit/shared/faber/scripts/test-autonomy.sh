#!/bin/bash
# =============================================================================
# test-autonomy.sh — contrato de autonomia (ARQUITETURA §24): o que o autonomy.sh
# check/start recusa, o que o start grava, e o G1 por contrato no gate-set.sh e
# no gate-check.sh.
# Hermético: tudo em mktemp -d; `gh` e `ssh` simulados no PATH.
# Uso: bash faber/scripts/test-autonomy.sh   Exit: 0 tudo ok · 1 alguma falha
# =============================================================================
set -u
unset GH_TOKEN GITHUB_TOKEN
SRC="$(cd "$(dirname "$0")" && pwd)"
SB=$(mktemp -d) || exit 1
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
# gh: $SB/protecao diz o que a main exige; ssh: só o alias lab responde
cat > "$SB/bin/gh" <<E
#!/bin/bash
p=\$(cat "$SB/protecao")
case "\$2:\$p" in
  repos/acme/demo/rules/branches/main:regra) echo '[{"type":"pull_request"}]' ;;
  repos/acme/demo/rules/branches/main:*) echo '[{"type":"deletion"}]' ;;
  repos/acme/demo/branches/main/protection:classica) echo '{"required_pull_request_reviews":{"required_approving_review_count":1}}' ;;
  *) echo 'Not Found' >&2; exit 1 ;;
esac
E
printf '#!/bin/bash\necho "$*" >> "%s/ssh.log"\ncase "$*" in *" lab "*) exit 0 ;; *) echo "sem rota" >&2; exit 255 ;; esac\n' "$SB" > "$SB/bin/ssh"
chmod +x "$SB/bin/gh" "$SB/bin/ssh"; export PATH="$SB/bin:$PATH"
echo regra > "$SB/protecao"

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
echo nenhuma > "$SB/protecao"; t "recusa: main sem proteção" 1 "sem proteção" "$A" check
echo classica > "$SB/protecao"; t "proteção clássica também vale" 0 "OK:" "$A" check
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

echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
