---
description: Fluxo de desenvolvimento pós-G1 — implementação (senior-developer e, com tela, frontend-developer), G3, diff congelado, review de contexto limpo, G4 e validação técnica G5 (QA ∥ db-guardian ∥ devsecops ∥ product-designer)
argument-hint: TASK-XXX
---

# /faber-develop

Demanda: **$ARGUMENTS** — pré-condição: estado `in-development` (G1 aprovado
por @@FABER_OWNER_NAME@@ via `/faber-approve`, ou por contrato, §24).

Este comando encoda a coreografia entre o G1 e o `/faber-validate`. Mecânica sempre
pelos scripts — nunca manual. Trabalhe no worktree da demanda.

0. **Revisão aprovada:** execute `faber/scripts/gate-check.sh TASK-XXX in-development`
   antes de invocar o developer, mesmo em retomada do mesmo estado. Se discovery
   mudou desde G1, o gate bloqueia: reconciliar e renovar aprovação antes de continuar.

1. **Implementação:** invoque o subagente `senior-developer` (Modo 2) com o
   contrato mínimo — paths de `spec.md` + `refinement.md` da demanda, nunca o
   dump do projeto. O handoff dele é validado pelo H5 (e conta em
   `invocations`; anti-loop §15). Via rápida (`lane: fast` no `state.yaml`):
   passe `model: "sonnet"` na chamada do Agent; depois de G3 falho (transição a
   `developed` bloqueada) ou review `blocked`, as chamadas seguintes vão com
   `model: "opus"`.
   **Com tela nova, redesenho ou mudança visual** (`ui_impact: true`): a interface é do
   `frontend-developer`, com os paths de `spec.md`, `refinement.md` e `design.md`. Há
   backend → `senior-developer` primeiro (avise no contrato que a tela não é dele) e o
   `frontend-developer` depois, nunca juntos; só interface → só o `frontend-developer`.
   Confira que há capturas em `screens/` antes de seguir.

2. **Developed + G3:**
   - `faber/scripts/transition.sh TASK-XXX developed`
     (o gate-check exige os logs de lint/build/test em `evidence/`);
   - `faber/scripts/gate-set.sh TASK-XXX G3 approved --by gate-check --evidence "evidence/<NN>-test-run.log"`
     — G3 é do `gate-check` (§18); o registro **espelha** a liberação da
     transição, com o NN real do log de teste. Sai 1 sem gravar se
     `gate-check.sh TASK-XXX developed` não liberar: corrija o que o BLOQUEIO aponta.
   - Via rápida: de `developed` a `pr-open` o `transition.sh` mede o diff real
     (`lane.sh check`). `BLOQUEIO: via rápida` com árvore suja → commite e
     repita. Promovida (`lane: full`, estado `refinement`, G1–G5 `pending`) →
     siga o `/faber-task` desde o refinamento (análise B, G2) e peça o G1 de
     novo. Escopo maior que o previsto ou correção só do sintoma (inclusive
     apontada no review) → `faber/scripts/lane.sh TASK-XXX full --reason "<motivo>"`, mesmo efeito.
     Saídas do `lane.sh`: 0 ok · 1 recusa ou bloqueio, nada gravado · 2 uso, YAML ou git ·
     3 promovida (já voltou a `refinement` sozinha).

3. **Push + diff congelado:**
   - `git push -u origin feature/TASK-XXX` (o destino `code-review` exige a
     branch no remoto — e o push dispara o CI da branch, usado no passo 6);
   - `faber/scripts/evidence.sh TASK-XXX diff -- faber/scripts/review-diff.sh`
     (o `--stat` lista todos os arquivos; lockfiles, gerados e os padrões de
     `FABER_REVIEW_DIFF_EXCLUDE` ficam fora do corpo, numa linha `omitido do diff`).

4. **Review de contexto limpo:**
   - `faber/scripts/transition.sh TASK-XXX code-review`;
   - invoque `code-reviewer` com **apenas**: `spec.md`, o path do diff
     congelado (lido por busca: Grep ou Read com `offset`/`limit`) e as seções
     citadas de `06-CONVENTIONS`/`03-SECURITY`. Nada de
     handoffs do dev ou narrativa da implementação (contamina).

5. **G4:** se o veredicto for `blocked` → espelhe as tarefas de correção na
   issue e regrida: `faber/scripts/transition.sh TASK-XXX in-development --reason "review: <resumo>"`
   (correções voltam por este mesmo fluxo). Senão:
   - `faber/scripts/gate-set.sh TASK-XXX G4 approved --by cto --evidence "review.md"`
   - `faber/scripts/transition.sh TASK-XXX validation`

6. **G5 — validações paralelas** (§5): dispare numa mesma rodada
   - `qa` (Modo 2): ACs + regressão; E2E via Skill `e2e-runner` quando
     `ui_impact: true` (evidência do comando **direto**, sem pipe);
   - `db-guardian` (Modo 2) se a demanda toca banco;
   - `product-designer` (Modo 2) se o `frontend-developer` atuou: `spec.md`, `design.md`
     e os paths de `screens/`. `rejected` em `design-review.md` = G5 vermelho;
   - `devsecops` (Papel 2): Sonar via Skill `sonar-gate` se `FABER_SONAR=on`;
     senão CI da branch: `faber/scripts/evidence.sh TASK-XXX ci-branch -- gh run list --branch feature/TASK-XXX --limit 3`
     e `... ci-run -- gh run view <run-id>`.
   Critério: tudo verde **ou exceção formal documentada** (Medium/Low, coverage —
   Critical/High jamais). "Não executado" jamais vira aprovado (CLAUDE.md §5).
   - Verde → `faber/scripts/gate-set.sh TASK-XXX G5 approved --by cto --evidence "evidence/<NN>-<slug>.log"`
   - Vermelho → regrida com motivo (`in-development`) e volte ao passo 1.
   Via rápida: sem subagentes. O CTO roda pelo `evidence.sh` os mesmos scripts
   (CI da branch ou Sonar; E2E via Skill `e2e-runner` se `ui_impact: true`) e
   aprova o G5 com esse log; os ACs já estão no teste do G3 e no review.

7. **Siga para `/faber-validate TASK-XXX`** — o G6 é de @@FABER_OWNER_NAME@@.

## Encadeamento (FABER_INTERACTION)

- **`gates`**: execute 1–7 sem parar, inclusive o `/faber-validate`; pare só no G6.
- **`step-by-step`**: pare após o G3, após o G4 e após o G5, aguardando ok.
