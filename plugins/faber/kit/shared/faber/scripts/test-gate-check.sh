#!/bin/bash
# =============================================================================
# test-gate-check.sh — Evidência executável do gate-check.sh do kit
# Cria um repo-sandbox descartável (com origin bare local para testar o
# ls-remote do destino code-review), gera instâncias de state.yaml por cenário
# e compara o resultado (LIBERADA/BLOQUEADA) com o esperado.
# Uso: bash test-gate-check.sh [dir-com-gate-check.sh]
#      (default: diretório deste script; o template é procurado em
#       ../templates/state.template.yaml e, na falta, ao lado dos scripts)
# =============================================================================
set -u
SRC="${1:-$(cd "$(dirname "$0")" && pwd)}"
GC_SRC="$SRC/gate-check.sh"
TPL_SRC="$SRC/../templates/state.template.yaml"
[ -f "$TPL_SRC" ] || TPL_SRC="$SRC/state.template.yaml"
[ -f "$GC_SRC" ] && [ -f "$TPL_SRC" ] || { echo "gate-check.sh/template não encontrados a partir de $SRC"; exit 1; }

SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
git init -q --bare "$SB/origin.git"
mkdir -p "$SB/repo"; cd "$SB/repo" || exit 1
git init -q -b main; git config user.email t@t; git config user.name t
git remote add origin "$SB/origin.git"
mkdir -p faber/scripts faber/templates faber/tasks
cp "$GC_SRC" faber/scripts/gate-check.sh
mkdir -p faber/scripts/lib faber/config
cp "$SRC/lib/config.sh" faber/scripts/lib/config.sh
for f in transition.sh gate-set.sh workflow-unlock.sh lane.sh effective-state.sh; do cp "$SRC/$f" faber/scripts/; done
# board.sh falso grava o que seria postado; diff-scan.sh falso devolve $SB/scan.out com exit $SB/scan.rc
printf '#!/bin/bash\necho "$*" >> "%s/board.log"\n' "$SB" > faber/scripts/board.sh
# shellcheck disable=SC2016  # o $(...) é do script gerado, não deste
printf '#!/bin/bash\ncat "%s/scan.out" 2>/dev/null; exit "$(cat "%s/scan.rc" 2>/dev/null || echo 0)"\n' "$SB" "$SB" \
  > faber/scripts/diff-scan.sh
chmod +x faber/scripts/*.sh
# template com owner='owner' (o kit traz @@FABER_OWNER@@; a instalação já vem renderizada)
sed -e "s/@@FABER_OWNER@@/owner/g" -e 's/^  owner: .*/  owner: "owner"/' \
    -e 's/^  approvers: .*/  approvers: ["owner", cto, gate-check]/' "$TPL_SRC" > faber/templates/state.template.yaml
# config do sandbox: owner genérico e módulo E2E ligado (para exercitar o gate do G5)
printf 'FABER_OWNER="owner"\nFABER_TRUNK="main"\nFABER_E2E="on"\n' > faber/config/faber.env
git add -A; git commit -qm base
git checkout -qb feature/TASK-500 && git push -qu origin feature/TASK-500 2>/dev/null
GC="faber/scripts/gate-check.sh"

PASS=0; FAIL=0
# timeout portátil: macOS não traz 'timeout' (GNU coreutils); tenta gtimeout
# (brew coreutils) e, na falta de ambos, roda sem timeout.
# (patch de portabilidade de Uhitlei, incorporado — item 6)
if command -v timeout >/dev/null 2>&1; then TO="timeout 10"
elif command -v gtimeout >/dev/null 2>&1; then TO="gtimeout 10"
else TO=""; fi
mk() {  # mk <pasta> <json-overrides>
  local d="faber/tasks/$1"; mkdir -p "$d/handoffs" "$d/evidence"
  python3 - "$d/state.yaml" "$2" <<'PY'
import json, sys, yaml
nomes = ["ready-for-development","technical-consensus","developed","code-review",
         "technical-validation","my-review","ready-for-pr","merge","done"]
base = {"task":"TASK-500","issue":500,"title":"t","type":"feature",
 "branch":"feature/TASK-500","pr":None,"related_to":None,
 "state":"intake","blocking":None,
 "created_at":"2026-07-22T10:00:00-03:00","updated_at":"2026-07-22T10:00:00-03:00",
 "history":[],
 "gates":{f"G{i+1}":{"name":n,"status":"pending","approver":None,"at":None,
                     "evidence":None,"note":None} for i,n in enumerate(nomes)},
 "invocations":[]}
def deep(dst, src):
    for k, v in src.items():
        if isinstance(v, dict) and isinstance(dst.get(k), dict): deep(dst[k], v)
        else: dst[k] = v
# G1 do owner por padrão: de developed a pr-open o gate-check exige G1, e cada
# caso testa uma causa só (os casos de G1 sobrescrevem)
base["gates"]["G1"].update(status="approved", approver="owner", at="2026-07-22T12:00:00-03:00")
deep(base, json.loads(sys.argv[2]))
open(sys.argv[1], "w").write(yaml.safe_dump(base, allow_unicode=True, sort_keys=False))
PY
}
APR() { echo "{\"status\":\"approved\",\"approver\":\"$1\",\"at\":\"2026-07-22T12:00:00-03:00\"$2}"; }

# ── geradores de evidência com o cabeçalho EXATO do evidence.sh ──
# (7 linhas '# ', acento em 'início', alinhamento por espaços, fecho em '─')
ev() {  # ev <pasta> <arquivo> <comando> <exit-code> [linha-do-corpo]
  local d="faber/tasks/$1/evidence"; mkdir -p "$d"
  {
    printf '# ── evidência executada por evidence.sh — NUNCA editar à mão ──\n'
    printf '# demanda/pasta: faber/tasks/%s\n' "$1"
    printf '# comando:       %s\n' "$3"
    printf '# início:        2026-08-12T12:00:00-0300\n'
    printf '# fim:           2026-08-12T12:02:00-0300 (duração: 120s)\n'
    printf '# exit code:     %s\n' "$4"
    [ -n "${EV_TREE:-}" ] && printf '# tree:          %s (HEAD 0000000)\n' "$EV_TREE"
    printf '# ────────────────────────────────────────────────────────────────\n'
    # corpo default = saída de uma execução real do Playwright (com o sumário
    # 'N passed' que a condição (iii) do AC-4 exige)
    printf '%s\n' "${5:-Running 12 tests using 1 worker

  12 passed (34.5s)}"
  } > "$d/$2"
}
# Réplica de um falso-positivo real observado no projeto de origem:
# 'bash -c' multi-linha — a linha '# comando:' só tem "bash -c", o corpo do
# script (que cita Playwright à vontade) fica DENTRO do cabeçalho, e o exit
# code é 0 porque o `grep`/`gh` rodou. O glob '*e2e*' aceitaria isto como
# "E2E executado" sem nenhum teste ter rodado; o AC-4 tem de recusar.
ev_inspecao() {  # ev_inspecao <pasta> <arquivo>
  local d="faber/tasks/$1/evidence"; mkdir -p "$d"
  {
    printf '# ── evidência executada por evidence.sh — NUNCA editar à mão ──\n'
    printf '# demanda/pasta: faber/tasks/%s\n' "$1"
    printf '# comando:       bash -c \n'
    printf 'echo "=== Status do job Playwright E2E Tests por evento ==="\n'
    printf 'gh run view 31518629934 --json jobs -q ".jobs[] | select(.name==\\"Playwright E2E Tests\\")"\n'
    printf 'grep -n "webServer|process.env.CI" playwright.config.ts\n'
    printf '# início:        2026-08-11T22:58:02-0300\n'
    printf '# fim:           2026-08-11T22:58:09-0300 (duração: 7s)\n'
    printf '# exit code:     0\n'
    printf '# ────────────────────────────────────────────────────────────────\n'
    printf 'Playwright E2E Tests  skipped\n'
    printf 'exit code: 0\n'
  } > "$d/$2"
}
caso() {  # caso <nome> <LIB|BLQ> <pasta> <destino> [args extras...]
  local nome="$1" esp="$2" pasta="$3" dest="$4"; shift 4
  local out rc
  # shellcheck disable=SC2086  # $TO precisa de word splitting ("timeout 10")
  out=$($TO bash "$GC" "faber/tasks/$pasta" "$dest" "$@" 2>&1); rc=$?
  local ok=0
  if [ $rc -eq 124 ]; then ok=0
  elif [ "$esp" = LIB ] && [ $rc -eq 0 ]; then ok=1
  elif [ "$esp" = BLQ ] && [ $rc -ne 0 ]; then ok=1; fi
  if [ $ok -eq 1 ]; then PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-56s esperado=%s rc=%s\n' "$st" "$nome" "$esp" "$rc"
  [ $ok -eq 0 ] && printf '       └─ %s\n' "$(echo "$out" | tail -3 | tr '\n' ' | ')"
}

# ── cenários ────────────────────────────────────────────────────────────────
mk d01 '{"state":"intake"}'
caso "happy: intake -> specifying"                    LIB d01 specifying

caso "estado-destino inexistente"                     BLQ d01 foo

mk d02 '{"state":"intake","_schema":{"x":1}}'
caso "vazamento de _schema na instância"              BLQ d02 specifying

mk d03 "{\"state\":\"refinement\",\"gates\":{\"G1\":$(APR cto '')}}"
caso "G1 approved por cto = autoaprovação"            BLQ d03 in-development

mk d04 "{\"state\":\"refinement\",\"gates\":{\"G1\":$(APR owner '')}}"
caso "G1 approved por owner -> in-development"      LIB d04 in-development

mk d05 '{"state":"in-development"}'
caso "developed sem logs de lint/build/test"          BLQ d05 developed
for f in 01-lint 02-build 03-test; do echo ok > "faber/tasks/d05/evidence/$f.log"; done
caso "G3: logs feitos à mão ('ok') bloqueiam"         BLQ d05 developed

# ── G3: vale o log mais recente de lint/build/test, com cabeçalho e exit 0 ──
g3() {  # g3 <pasta> <exit-do-test>: lint e build verdes + NN-test com o exit dado
  mk "$1" '{"state":"in-development"}'
  ev "$1" 01-lint.log "npm run lint" 0 "ok"
  ev "$1" 02-build.log "npm run build" 0 "ok"
  ev "$1" 03-test.log "npm run test" "$2" "saída"
}
g3 d39 0
caso "G3: lint, build e test verdes pelo evidence.sh"  LIB d39 developed

g3 d40 1
caso "G3: test vermelho (exit 1) bloqueia"            BLQ d40 developed

g3 d41 0
printf '# comando:       npm run test\n# exit code:     0\n' > faber/tasks/d41/evidence/04-test.log
caso "G3: log sem a 1ª linha do evidence.sh bloqueia" BLQ d41 developed

g3 d45 0
printf '# ── evidência executada por evidence.sh — NUNCA editar à mão ──\n# exit code:     0\nok\n' \
  > faber/tasks/d45/evidence/04-test.log
caso "G3: 1ª linha do evidence.sh sem '# comando:'"   BLQ d45 developed

g3 d42 0
ev d42 04-repro.log "npm run test -- bug" 1 "1 failed"
ev d42 05-test-repro.log "npm run test -- bug" 1 "1 failed"
caso "G3: repro vermelho (mais novo) não atrapalha"   LIB d42 developed

# 9 < 10: a ordem é numérica, não alfabética
mk d43 '{"state":"in-development"}'
ev d43 7-lint.log "npm run lint" 0 "ok"; ev d43 8-build.log "npm run build" 0 "ok"
ev d43 9-test.log "npm run test" 1 "1 failed"; ev d43 10-test.log "npm run test" 0 "ok"
caso "G3: vermelho antigo + verde novo libera"        LIB d43 developed

mk d44 '{"state":"in-development"}'
ev d44 7-lint.log "npm run lint" 0 "ok"; ev d44 8-build.log "npm run build" 0 "ok"
ev d44 9-test.log "npm run test" 0 "ok"; ev d44 10-test.log "npm run test" 1 "1 failed"
caso "G3: verde antigo + vermelho novo bloqueia"      BLQ d44 developed

# rótulo por slug: igual ou 'rótulo-*'; nome que só contém a palavra não conta
g3 d46 1
ev d46 04-rebuild-docs.log "npm run docs" 0 "ok"; ev d46 05-latest-smoke.log "npm run smoke" 0 "ok"
ev d46 06-e2e-test.log "npx playwright test" 0 "ok"; ev d46 07-eslint-fix.log "npx eslint --fix ." 0 "ok"
caso "G3: test vermelho + rebuild/latest/e2e-test verdes bloqueia" BLQ d46 developed
g3 d47 1
ev d47 04-test-run.log "npm run test:run" 0 "ok"; ev d47 05-build-validation.log "npm run build" 0 "ok"
ev d47 06-lint-post-merge.log "npm run lint" 0 "ok"
caso "G3: test-run, build-validation e lint-post-merge valem" LIB d47 developed

mk d06 "{\"state\":\"developed\",\"task\":\"TASK-501\",\"issue\":501,\"branch\":\"feature/TASK-501\",\"gates\":{\"G3\":$(APR gate-check ',"evidence":"evidence/03-test.log"')}}"
caso "code-review sem push da branch no origin"       BLQ d06 code-review

mk d07 "{\"state\":\"developed\",\"gates\":{\"G3\":$(APR gate-check ',"evidence":"evidence/03-test.log"')}}"
caso "code-review com branch publicada (ls-remote)"   LIB d07 code-review

# ── G1 de developed a pr-open (todas as vias): nenhum salto passa do G1 ─────
G1P='"G1":{"status":"pending","approver":null,"at":null}'
g3 d50 0
python3 - faber/tasks/d50/state.yaml <<'PY2'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1])); d["gates"]["G1"].update(status="pending", approver=None, at=None)
yaml.safe_dump(d, open(sys.argv[1], "w"), sort_keys=False)
PY2
caso "developed sem G1 (logs verdes)"                 BLQ d50 developed
mk d51 "{\"state\":\"developed\",\"gates\":{$G1P,\"G3\":$(APR gate-check ',"evidence":"evidence/03-test.log"')}}"
caso "code-review sem G1 (G3 ok, branch publicada)"   BLQ d51 code-review
mk d52 "{\"state\":\"ready-for-pr\",\"pr\":\"#9\",\"gates\":{$G1P,\"G7\":$(APR cto '')}}"
caso "pr-open sem G1"                                 BLQ d52 pr-open

mk d08 "{\"state\":\"developed\",\"gates\":{\"G3\":$(APR cto ',"evidence":"evidence/x.log"')}}"
caso "G3 approved por cto (mapa §18 rejeita)"         BLQ d08 code-review

G18="{\"G1\":$(APR owner ''),\"G2\":$(APR cto ''),\"G3\":$(APR gate-check ',"evidence":"evidence/03-test.log"'),\"G4\":$(APR cto ''),\"G5\":$(APR cto ',"evidence":"evidence/05-e2e.log"'),\"G6\":$(APR owner ''),\"G7\":$(APR cto ''),\"G8\":$(APR owner '')}"
mk d09 "{\"state\":\"pr-open\",\"pr\":\"#77\",\"gates\":$G18}"
caso "entrar em done bloqueia (derivado do merge), mesmo com G1-G8 ok" BLQ d09 'done'

mk d11 '{"state":"specifying"}'
printf 'de: po\npara: cto\n' > faber/tasks/d11/handoffs/01-po-to-cto.md
caso "handoff sem evidências referenciadas"           BLQ d11 refinement

mk d12 '{"state":"specifying"}'
echo spec > faber/tasks/d12/spec.md
echo log > faber/tasks/d12/evidence/01-spec.log
printf 'evidence: [evidence/01-spec.log, https://sonar.exemplo/branch]\n' > faber/tasks/d12/handoffs/01-po-to-cto.md
caso "handoff com arquivo real + URL"       LIB d12 refinement

mk d13 '{"state":"specifying"}'
echo spec > faber/tasks/d13/spec.md
echo log > faber/tasks/d13/evidence/01.log
printf 'evidence: [evidence/01.log]\n' > faber/tasks/d13/handoffs/2-a.md
printf 'de: x\npara: y\n' > faber/tasks/d13/handoffs/10-b.md
caso "ordenação numérica: 10-b (inválido) é o último" BLQ d13 refinement

mk d14 '{"state":"refinement","invocations":[{"agent":"senior-developer","at":"t1","input":"h/02.md"},{"agent":"senior-developer","at":"t2","input":"h/02.md"},{"agent":"senior-developer","at":"t3","input":"h/02.md"}]}'
caso "anti-loop: 3ª invocação idêntica"               BLQ d14 ready-for-dev

mk d15 '{"state":"validation"}'
caso "regressão validation -> specifying sem motivo"  BLQ d15 specifying
caso "regressão com --reason registrado"              LIB d15 specifying --reason "qa reprovou cenário 3"

mk d16 "{\"state\":\"done\",\"gates\":$G18}"
caso "sair de done é proibido"                        BLQ d16 in-development --reason "x"

mk d17 '{"state":"blocked","blocking":{"reason":"aguardando token","since":"t","previous_state":"refinement"}}'
echo spec > faber/tasks/d17/spec.md
caso "blocked -> estado diferente da origem"          BLQ d17 specifying --reason "x"
caso "blocked -> retorna à origem (refinement)"       LIB d17 refinement

mk d18 '{"state":"intake"}'
caso "--reason sem valor não trava"         BLQ d18 cancelled --reason

# ui_impact já declarado em d19/d20: estes casos testam o placeholder,
# não o campo novo — cada caso com uma causa só.
mk d19 '{"state":"refinement","ui_impact":false}'
printf '# Spec\nAC-1: {{...}} ainda pending\n' > faber/tasks/d19/spec.md
echo ref > faber/tasks/d19/refinement.md
caso "ready-for-dev com placeholder {{"       BLQ d19 ready-for-dev

mk d20 '{"state":"refinement","ui_impact":false}'
printf '# Spec\nAC-1: dado X, quando Y, entao Z\n' > faber/tasks/d20/spec.md
echo ref > faber/tasks/d20/refinement.md
caso "ready-for-dev com spec limpa"                   LIB d20 ready-for-dev

# ── gate de E2E no G5 ─────────────────────────────
G5OK="{\"G5\":$(APR cto ',"evidence":"evidence/05-qa.log"')}"

mk d21 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
caso "(a) UI=true sem nenhuma evidência de E2E"       BLQ d21 my-review
ev d21 06-e2e-taxonomia.log "npx playwright test --project=chromium e2e/taxonomia.spec.ts --workers=1" 0
caso "(b) UI=true com playwright exit 0 (executado)"  LIB d21 my-review

mk d22 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev_inspecao d22 01-ci-e2e-inspecao.log
caso "(c) falso-positivo: log de inspeção com 'e2e'"  BLQ d22 my-review

mk d23 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d23 01-e2e-suite-vermelha.log "npx playwright test --project=chromium" 1
caso "(c) falso-positivo: playwright com exit code 1" BLQ d23 my-review

mk d24 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
printf '# comando:       npx playwright test\n# exit code:     0\n' \
  > faber/tasks/d24/evidence/01-e2e-forjado.log
caso "(c) falso-positivo: e2e forjado à mão"          BLQ d24 my-review

# (e) falsos-positivos que sobreviviam a "playwright + exit 0" (casos reais).
mk d32 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d32 09-guard-alvo-local-libera.log "npx playwright test --list --project=chromium" 0 \
  "Listing tests:
  e2e/auth.spec.ts:12:3 › login
Total: 36 tests in 6 files"
caso "(e) --list enumera, não executa"                BLQ d32 my-review

mk d33 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d33 03-playwright-capacidade-b.log "bash /tmp/scratchpad/b2-playwright.sh" 0 \
  "  36 passed (39.5s)"
caso "(e) 'playwright' vem do NOME do script (wrapper)" BLQ d33 my-review

mk d34 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d34 16-playwright-zero-testes.log "npx playwright test --project=chromium --grep=@naoexiste" 0 \
  "Running 0 tests using 0 workers"
caso "(e) exit 0 sem sumário de execução no corpo"     BLQ d34 my-review

mk d35 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d35 14-smoke-auth-spec-no-harness.log "npx playwright test --project=chromium e2e/auth.spec.ts --reporter=list" 0 \
  "Running 7 tests using 1 worker
  ✓  1 [chromium] › e2e/auth.spec.ts:12:3 › login (2.1s)
  7 passed (18.0s)"
caso "(e) execução real: comando + exit 0 + N passed"  LIB d35 my-review

# (f) o pipe (causa) e a suíte parcialmente vermelha (efeito).
mk d36 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d36 17-e2e-com-pipe.log "bash -c npx playwright test --project=chromium | tail -20" 0 \
  "  10 passed (30.2s)"
caso "(f) pipe no comando rouba o exit code"          BLQ d36 my-review

mk d37 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d37 18-e2e-parcialmente-vermelha.log "npx playwright test --project=chromium" 0 \
  "  2 failed
    e2e/taxonomia.spec.ts:44:5 › admin cria 4o nivel
  10 passed (30.2s)"
caso "(f) suíte parcialmente vermelha (N failed)"     BLQ d37 my-review

mk d38 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
ev d38 19-e2e-verde-sem-pipe.log "npx playwright test --project=chromium e2e/taxonomia.spec.ts" 0 \
  "Running 12 tests using 1 worker
  12 passed (41.0s)"
caso "(f) execução legítima segue liberando"          LIB d38 my-review

mk d25 "{\"state\":\"validation\",\"ui_impact\":false,\"gates\":$G5OK}"
caso "(d) UI=false sem E2E (banco/infra/doc)"   LIB d25 my-review

mk d26 "{\"state\":\"validation\",\"gates\":$G5OK}"
caso "(d) ui_impact ausente (demanda anterior)"       LIB d26 my-review

# ── chave em português não é lida: tem de ser recusada, não ignorada ────────
mk d45 "{\"state\":\"validation\",\"impacto_ui\":true,\"gates\":$G5OK}"
caso "chave portuguesa (impacto_ui) é rejeitada"      BLQ d45 my-review

mk d46 '{"state":"intake","demanda":"TASK-500","titulo":"t","tipo":"bug","criada_em":"t"}'
caso "chaves portuguesas (demanda/titulo/tipo)"       BLQ d46 specifying

# ── blocked/cancelled não dependem do último handoff ────────────────────────
mk d47 '{"state":"specifying","blocking":{"reason":"aguardando token","since":"t","previous_state":"specifying"}}'
echo spec > faber/tasks/d47/spec.md
printf 'from_agent: po\nto_agent: cto\n' > faber/tasks/d47/handoffs/01-po-to-cto.md
caso "handoff inválido segue barrando o avanço"       BLQ d47 refinement
caso "blocked com último handoff inválido"            LIB d47 blocked
caso "cancelled com último handoff inválido"          LIB d47 cancelled --reason "owner desistiu"

# ── ui_impact obrigatório em ready-for-dev ───────
spec_ok() { printf '# Spec\nAC-1: dado X, quando Y, entao Z\n' > "faber/tasks/$1/spec.md"
            echo ref > "faber/tasks/$1/refinement.md"; }

mk d27 '{"state":"refinement"}'; spec_ok d27
caso "ready-for-dev NOVA sem ui_impact declarado"     BLQ d27 ready-for-dev

mk d28 '{"state":"refinement","ui_impact":true}'; spec_ok d28
caso "ready-for-dev NOVA com ui_impact: true"         LIB d28 ready-for-dev

mk d29 '{"state":"refinement","ui_impact":"sim"}'; spec_ok d29
caso "ui_impact com valor não-booleano ('sim')"       BLQ d29 ready-for-dev

# Compatibilidade: demanda ANTERIOR à regra não é travada retroativamente —
# o histórico prova que ela já entrou em ready-for-dev sob o regime antigo.
mk d30 '{"state":"validation","history":[{"from_state":"refinement","to_state":"ready-for-dev","at":"2026-08-01T10:00:00-03:00","by":"cto","reason":null}]}'
spec_ok d30
caso "volta a ready-for-dev: antiga com histórico"    LIB d30 ready-for-dev --reason "DoR reaberto"

# Mesma compatibilidade pelo outro fato estrutural: estado atual já é posterior
# a ready-for-dev (histórico vazio, como em demandas migradas na mão).
mk d31 '{"state":"in-development"}'; spec_ok d31
caso "volta a ready-for-dev: antiga sem histórico"    LIB d31 ready-for-dev --reason "DoR reaberto"

# ── mensagens: o bloqueio manda corrigir a chave/valor do contrato em inglês ──
msg() {  # msg <nome> <texto esperado> <pasta> <destino> [args extras...]
  local nome="$1" txt="$2" pasta="$3" dest="$4"; shift 4
  local out; out=$(bash "$GC" "faber/tasks/$pasta" "$dest" "$@" 2>&1)
  if printf '%s' "$out" | grep -qF -- "$txt" && \
     ! printf '%s' "$out" | grep -qE "impacto_ui|bloqueio\.|minha-avaliacao|nao-aplicavel|'aprovado'"; then
    PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-56s cita=%s\n' "$st" "$nome" "$txt"
  [ "$st" = "OK  " ] || printf '       └─ %s\n' "$(echo "$out" | grep -v '^RESULTADO' | tr '\n' ' ')"
}
mk d48 '{"state":"intake"}'
msg "blocked sem motivo cita blocking.reason"          "blocking.reason obrigatório" d48 blocked
msg "blocked sem origem cita blocking.previous_state"  "blocking.previous_state 'None' inválido" d48 blocked
msg "saída de blocked cita blocking.previous_state"    "retornar a blocking.previous_state 'refinement'" d17 specifying --reason "x"
msg "ui_impact 'sim' cita ui_impact"                   "ui_impact 'sim' inválido" d29 ready-for-dev
msg "ready-for-dev sem ui_impact cita 'ui_impact'"     "campo 'ui_impact'" d27 ready-for-dev
msg "entrar em done cita derivado e close-task.sh"      "done é derivado do merge (§6.3), não se transiciona para ele. Como resolver: depois do merge da PR (G8), rode faber/scripts/close-task.sh" d09 'done'
mk d49 "{\"state\":\"validation\",\"ui_impact\":true,\"gates\":$G5OK}"
msg "my-review sem E2E cita my-review e ui_impact"     "my-review: ui_impact=true" d49 my-review
msg "code-review sem G1 cita G1"                       "code-review: G1" d51 code-review

# ── E5: AVISO[slug]; vira BLOQUEIO com o slug em FABER_GUARDS_BLOCK ─────────
av() {  # av <nome> <LIB|BLQ> <texto que sai | !texto que não sai> <pasta> <destino> [args...]
  local nome="$1" esp="$2" txt="$3" pasta="$4" dest="$5"; shift 5
  local out rc ok=0
  cp faber/config/faber.env "$SB/env.av"     # LISTA=<slugs> av ...: FABER_GUARDS_BLOCK no faber.env
  [ -z "${LISTA:-}" ] || echo "FABER_GUARDS_BLOCK=\"$LISTA\"" >> faber/config/faber.env
  out=$(bash "$GC" "faber/tasks/$pasta" "$dest" "$@" 2>&1); rc=$?
  cp "$SB/env.av" faber/config/faber.env
  case "$txt" in
    (!*) printf '%s' "$out" | grep -qF -- "${txt#!}" || ok=1 ;;
    (*)  printf '%s' "$out" | grep -qF -- "$txt" && ok=1 ;;
  esac
  { [ "$esp" = LIB ] && [ $rc -eq 0 ]; } || { [ "$esp" = BLQ ] && [ $rc -ne 0 ]; } || ok=0
  if [ $ok -eq 1 ]; then PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-56s esperado=%s rc=%s\n' "$st" "$nome" "$esp" "$rc"
  [ $ok -eq 0 ] && printf '       └─ %s\n' "$(echo "$out" | grep -v '^RESULTADO' | tr '\n' ' ')"
}
# shellcheck source=lib/config.sh
arv() ( . faber/scripts/lib/config.sh; faber_tree . )
cm() { git add -A "$@" && git commit -q -m "teste: $*"; }
mkdir -p src; echo a > src/app.js; cm src

# evidência ligada à versão do código (# tree:)
EV_TREE=$(arv) g3 d60 0
av "stale: log da árvore atual passa"                 LIB '!AVISO[stale-evidence]' d60 developed
echo b >> src/app.js
av "stale: código editado depois do log = AVISO"      LIB 'AVISO[stale-evidence]: evidence/01-lint.log' d60 developed
av "stale: o aviso cita o arquivo mudado"             LIB 'mudou: src/app.js' d60 developed
LISTA=stale-evidence \
av "stale: com o slug na lista = BLOQUEIO"            BLQ 'BLOQUEIO: [stale-evidence]' d60 developed
EV_TREE=$(arv) g3 d61 0
cm src
av "stale: commit sem mudar conteúdo segue fresco"    LIB '!AVISO[stale-evidence]' d61 developed
echo nota > faber/tasks/d61/notes.md; cm faber/tasks/d61
av "stale: mexer em faber/tasks não envelhece"        LIB '!AVISO[stale-evidence]' d61 developed
g3 d63 0
av "stale: log sem '# tree:' = AVISO"                 LIB "evidence/01-lint.log é de outra versão do código; sem '# tree:'" d63 developed
mk d62 "{\"state\":\"my-review\",\"gates\":{\"G6\":$(APR owner '')}}"
for r in 01-lint 02-build 03-test; do EV_TREE=$(arv) ev d62 "$r.log" "npm run x" 0 ok; done
av "stale: ready-for-pr com log da árvore atual"      LIB '!AVISO[stale-evidence]' d62 ready-for-pr
echo c >> src/app.js; cm src
av "stale: commit de código novo antes do ready-for-pr" LIB 'AVISO[stale-evidence]: evidence/03-test.log' d62 ready-for-pr

# diff-scan.sh (aqui o falso): cada achado vira AVISO[slug]; não rodar fecha se algum slug do diff bloqueia
EV_TREE=$(arv) g3 d64 0
printf 'secret src/a.js:3 aws-access-key\ndebug-log src/b.ts:7 console.log\n' > "$SB/scan.out"
av "diff-scan: achado vira AVISO[slug]"               LIB 'AVISO[secret]: src/a.js:3 aws-access-key' d64 developed
LISTA=secret \
av "diff-scan: slug na lista vira BLOQUEIO"           BLQ 'BLOQUEIO: [secret] src/a.js:3' d64 developed
LISTA=secret \
av "diff-scan: slug fora da lista segue AVISO"        BLQ 'AVISO[debug-log]: src/b.ts:7' d64 developed
LISTA="bogus,secret" \
av "guards-block: slug desconhecido avisa"            BLQ "AVISO[guards-block]: slug desconhecido 'bogus'" d64 developed
LISTA="secret debug-log" \
av "guards-block: lista com espaço avisa"             LIB "AVISO[guards-block]: slug desconhecido 'secret debug-log'" d64 developed
LISTA="secret,no-verify" \
av "guards-block: slug conhecido não avisa"           BLQ '!AVISO[guards-block]' d64 developed
av "diff-scan: roda também em ready-for-pr"           LIB 'AVISO[secret]' d62 ready-for-pr
cp faber/config/faber.env "$SB/env.bak"; echo 'FABER_GUARDS_BLOCK="secret"' >> faber/config/faber.env
FABER_GUARDS_BLOCK="" \
av "variável de ambiente não afrouxa o faber.env"     BLQ 'BLOQUEIO: [secret]' d64 developed
cp "$SB/env.bak" faber/config/faber.env
echo "fatal: sem base" > "$SB/scan.out"; echo 2 > "$SB/scan.rc"
av "diff-scan não rodou = AVISO[diff-scan]"           LIB 'AVISO[diff-scan]: diff-scan.sh não rodou (exit 2)' d64 developed
LISTA=test-skip \
av "diff-scan não rodou + slug do diff na lista = BLOQUEIO" BLQ 'BLOQUEIO: [diff-scan]' d64 developed
LISTA=review-rounds \
av "diff-scan não rodou + só slug alheio = AVISO"     LIB 'AVISO[diff-scan]' d64 developed
rm -f "$SB/scan.out" "$SB/scan.rc"

# teto de voltas da revisão (in-development): 3ª volta avisa; só o G1 aprovado de novo zera
V='{"from_state":"code-review","to_state":"in-development","at":"t","by":"cto","reason":"r"}'
VV='{"from_state":"validation","to_state":"in-development","at":"t","by":"cto","reason":"r"}'
BQ='{"from_state":"blocked","to_state":"code-review","at":"t","by":"cto","reason":null}'
BI='{"from_state":"code-review","to_state":"blocked","at":"t","by":"cto","reason":"r"}'
mk d70 '{"state":"code-review"}'
av "voltas: 1ª volta passa"                           LIB '!AVISO[review-rounds]' d70 in-development --reason r
mk d71 "{\"state\":\"code-review\",\"history\":[$V]}"
av "voltas: 2ª volta passa"                           LIB '!AVISO[review-rounds]' d71 in-development --reason r
mk d72 "{\"state\":\"validation\",\"history\":[$V,$VV]}"
av "voltas: 3ª volta = AVISO"                         LIB 'AVISO[review-rounds]: 3ª volta' d72 in-development --reason r
LISTA=review-rounds \
av "voltas: 3ª volta com o slug na lista = BLOQUEIO"  BLQ 'BLOQUEIO: [review-rounds]' d72 in-development --reason r
mk d73 "{\"state\":\"code-review\",\"history\":[$V,$VV,$BI,$BQ]}"
av "voltas: ir e voltar de blocked não zera a conta"  LIB 'aprovar o G1 de novo' d73 in-development --reason r
volta() { echo "{\"from_state\":\"$1\",\"to_state\":\"in-development\",\"at\":\"2026-07-22T$2:00:00-03:00\",\"by\":\"cto\",\"reason\":\"r\"}"; }
mk d74 "{\"state\":\"code-review\",\"history\":[$(volta code-review 11),$(volta validation 11)]}"
av "voltas: G1 aprovado de novo depois zera a conta"  LIB '!AVISO[review-rounds]' d74 in-development --reason r
mk d75 "{\"state\":\"code-review\",\"history\":[$(volta code-review 13),$(volta validation 13)]}"
av "voltas: depois do G1 continuam contando"          LIB 'AVISO[review-rounds]' d75 in-development --reason r

# transition.sh grava os avisos no log.md, commita o log.md e cita os slugs no comentário
EV_TREE=$(arv) g3 d80 0
echo d >> src/app.js
printf 'secret src/a.js:3 aws-access-key\n' > "$SB/scan.out"
TOUT=$(bash faber/scripts/transition.sh d80 developed 2>&1); TRC=$?
rm -f "$SB/scan.out"
if [ $TRC -eq 0 ] && grep -q -- '-> developed AVISO\[stale-evidence\]: evidence/01-lint.log' faber/tasks/d80/log.md \
   && grep -q -- '-> developed AVISO\[secret\]: src/a.js:3' faber/tasks/d80/log.md \
   && git show --name-only --format= HEAD | grep -qx faber/tasks/d80/log.md \
   && grep -q 'avisos: secret,stale-evidence' "$SB/board.log"; then
  PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
printf '%-6s %-56s rc=%s\n' "$st" "transition: avisos no log.md, no commit e no comentário" "$TRC"
[ "$st" = "OK  " ] || printf '       └─ %s\n' "$(echo "$TOUT" | tail -5 | tr '\n' ' ')"

# diff-scan.sh --report (o real) conta disparos e o que persistiu até ready-for-pr
if [ -f "$SRC/diff-scan.sh" ]; then
  R="$SB/rep"; mkdir -p "$R/faber/scripts/lib" "$R/faber/config" "$R/faber/tasks/TASK-1" "$R/faber/tasks/TASK-2"
  cp "$SRC/diff-scan.sh" "$R/faber/scripts/"; cp "$SRC/lib/config.sh" "$R/faber/scripts/lib/"
  cp faber/config/faber.env "$R/faber/config/"
  printf -- '- t TASK-1 -> developed AVISO[stale-evidence]: x\n- t TASK-1 -> developed AVISO[secret]: y\n- t TASK-1 -> ready-for-pr AVISO[stale-evidence]: x\n' \
    > "$R/faber/tasks/TASK-1/log.md"
  printf -- '- t TASK-2 -> developed AVISO[secret]: y\n- t AVISO[no-verify]: git commit\n' > "$R/faber/tasks/TASK-2/log.md"
  ROUT=$(cd "$R" && git init -q && bash faber/scripts/diff-scan.sh --report 2>&1)
else ROUT="diff-scan.sh ausente em $SRC"; fi
if printf '%s\n' "$ROUT" | grep -qx 'secret disparou=2 persistiu=0' \
   && printf '%s\n' "$ROUT" | grep -qx 'stale-evidence disparou=1 persistiu=1' \
   && printf '%s\n' "$ROUT" | grep -qx 'no-verify disparou=1 persistiu=0'; then
  PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
printf '%-6s %s\n' "$st" "diff-scan.sh --report conta disparou/persistiu"
[ "$st" = "OK  " ] || printf '       └─ %s\n' "$(echo "$ROUT" | tr '\n' ' ')"

# ── entrada em pr-open (consolidação documental) e done derivado ──
rfp() { echo "{\"from_state\":\"my-review\",\"to_state\":\"ready-for-pr\",\"at\":\"$1\",\"by\":\"cto\",\"reason\":null}"; }
pro() {  # pro <pasta> [json extra] — ready-for-pr com G7, ready-for-pr às 11h (a evidência do ev() é das 12h)
  mk "$1" "{\"state\":\"ready-for-pr\",\"pr\":null,\"history\":[$(rfp 2026-08-12T11:00:00-03:00)],\"gates\":{\"G7\":$(APR cto '')}${2:-}}"
}
docw() {  # docw <pasta> — handoff do doc-writer com a evidência do evidence.sh
  ev "$1" 05-specs-sync.log "git diff --stat origin/develop -- specs/" 0 " specs/x.md | 2 +-"
  printf 'task: TASK-500\nfrom_agent: doc-writer\nto_agent: cto\nevidence: [evidence/05-specs-sync.log]\n' \
    > "faber/tasks/$1/handoffs/01-doc-to-cto.md"
}
pro p01
av "pr-open sem doc-writer nem doc_sync: diz como resolver" BLQ 'Como resolver' p01 pr-open
pro p02; docw p02
caso "pr-open com handoff do doc-writer (pr vazio)"   LIB p02 pr-open
mk p03 "{\"state\":\"ready-for-pr\",\"history\":[$(rfp 2026-08-12T13:00:00-03:00)],\"gates\":{\"G7\":$(APR cto '')}}"; docw p03
av "pr-open com doc-writer anterior ao ready-for-pr"  BLQ 'anterior à última entrada em ready-for-pr/developed' p03 pr-open
pro p10; docw p10   # B-4: uma evidência nova não libera um handoff que também lista uma velha
ev p10 04-specs-sync-velho.log "git diff --stat origin/develop -- specs/" 0 " specs/x.md | 2 +-"
sed -i.bak 's/^# início:        2026-08-12T12:00:00-0300/# início:        2026-08-12T10:00:00-0300/' faber/tasks/p10/evidence/04-specs-sync-velho.log
printf 'task: TASK-500\nfrom_agent: doc-writer\nto_agent: cto\nevidence: [evidence/05-specs-sync.log, evidence/04-specs-sync-velho.log]\n' \
  > faber/tasks/p10/handoffs/01-doc-to-cto.md
av "pr-open com doc-writer misturando evidência velha" BLQ 'evidência anterior à última entrada' p10 pr-open
# via rápida: voltou a developed e não passou de novo por ready-for-pr — o handoff velho não vale
dev() { rfp "$1" | sed 's/"to_state":"ready-for-pr"/"to_state":"developed"/'; }
mk p11 "{\"state\":\"ready-for-pr\",\"history\":[$(dev 2026-08-12T13:00:00-03:00)],\"gates\":{\"G7\":$(APR cto '')}}"; docw p11
av "pr-open só com developed no history: doc-writer velho" BLQ 'ready-for-pr/developed' p11 pr-open
mk p12 "{\"state\":\"ready-for-pr\",\"history\":[$(rfp 2026-08-12T11:00:00-03:00),$(dev 2026-08-12T13:00:00-03:00)],\"gates\":{\"G7\":$(APR cto '')}}"; docw p12
av "pr-open com volta a developed depois do doc-writer"  BLQ 'ready-for-pr/developed' p12 pr-open
mk p13 "{\"state\":\"ready-for-pr\",\"history\":[$(dev 2026-08-12T11:00:00-03:00)],\"gates\":{\"G7\":$(APR cto '')}}"; docw p13
caso "pr-open só com developed, doc-writer depois"    LIB p13 pr-open
pro p04 ',"doc_sync":{"status":"not-applicable","reason":"só scripts da fábrica"}'
caso "pr-open com doc_sync not-applicable + motivo"   LIB p04 pr-open
pro p05 ',"doc_sync":{"status":"not-applicable","reason":" "}'
av "pr-open com doc_sync not-applicable sem motivo"   BLQ 'sem motivo' p05 pr-open
pro p06; git add faber/tasks/p06; git commit -qm p06
TOUT=$(bash faber/scripts/transition.sh p06 pr-open --doc-sync-na "só scripts da fábrica" 2>&1); TRC=$?
if [ $TRC -eq 0 ] && git show HEAD:faber/tasks/p06/state.yaml | grep -q 'reason: só scripts da fábrica'; then
  PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
printf '%-6s %-56s rc=%s\n' "$st" "transition --doc-sync-na grava doc_sync no commit" "$TRC"
[ "$st" = "OK  " ] || printf '       └─ %s\n' "$(echo "$TOUT" | tail -3 | tr '\n' ' ')"
pro p07; antes=$(cksum < faber/tasks/p07/state.yaml)
bash faber/scripts/transition.sh p07 pr-open --doc-sync-na " " >/dev/null 2>&1; TRC=$?
if [ $TRC -ne 0 ] && [ "$(cksum < faber/tasks/p07/state.yaml)" = "$antes" ]; then
  PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
printf '%-6s %-56s rc=%s\n' "$st" "transition --doc-sync-na bloqueado desfaz o rascunho" "$TRC"
# done derivado: a cópia do trunk (origin/main) em pr-open = PR mergeada
mk p08 "{\"state\":\"pr-open\",\"gates\":{\"G7\":$(APR cto '')}}"
git add faber/tasks/p08; git commit -qm p08; git push -q origin HEAD:main; git fetch -q origin
caso "done derivado: sair de pr-open bloqueia"        BLQ p08 in-development --reason "x"
av "done derivado: cancelar também bloqueia"          BLQ 'close-task.sh' p08 cancelled --reason "x"
mk p09 "{\"state\":\"pr-open\",\"gates\":{\"G7\":$(APR cto '')}}"
caso "pr-open só na branch segue liberando a saída"   LIB p09 cancelled --reason "x"

# gravação segura do state.yaml: safe_dump quebrado no meio não deixa o arquivo pela metade
SC="$SB/sc"; mkdir -p "$SC"
cat > "$SC/sitecustomize.py" <<'PY'
import yaml
def _quebra(data, stream=None, **kw):
    if stream is not None:
        stream.write("task: partial\n"); stream.flush()
    raise RuntimeError("safe_dump quebrado de proposito")
yaml.safe_dump = _quebra
PY
grav() {  # grav <nome> <pasta> <comando...>: state.yaml intacto e exit != 0
  local nome="$1" pasta="$2"; shift 2
  local antes depois rc
  antes=$(cksum < "faber/tasks/$pasta/state.yaml")
  PYTHONPATH="$SC" "$@" >/dev/null 2>&1; rc=$?
  depois=$(cksum < "faber/tasks/$pasta/state.yaml")
  if [ "$antes" = "$depois" ] && [ $rc -ne 0 ]; then PASS=$((PASS+1)); st="OK  "; else FAIL=$((FAIL+1)); st="FALHOU"; fi
  printf '%-6s %-56s rc=%s\n' "$st" "gravação segura: $nome" "$rc"
}
# (cada caso recria o state: um state truncado faria o seguinte falhar antes de gravar)
mk d90 '{"state":"intake"}'; grav "gate-set"           d90 bash faber/scripts/gate-set.sh d90 G2 not-applicable --by cto
mk d90 '{"state":"intake"}'; grav "transition"         d90 bash faber/scripts/transition.sh d90 specifying
mk d90 '{"state":"intake"}'; grav "transition blocked" d90 bash faber/scripts/transition.sh d90 blocked --reason x
mk d90 '{"state":"intake"}'; grav "workflow-unlock"    d90 bash faber/scripts/workflow-unlock.sh d90 --by owner
mk d90 '{"state":"refinement","lane":"fast"}'; grav "lane.sh full" d90 bash faber/scripts/lane.sh d90 full --reason x

echo
echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]