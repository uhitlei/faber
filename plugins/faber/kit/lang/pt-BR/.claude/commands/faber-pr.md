---
description: Pós-G6 — confere os gates, integra o trunk, consolida a documentação na própria branch, registra o G7 e abre a PR única da demanda
argument-hint: TASK-XXX
---

# /faber-pr

Demanda: **$ARGUMENTS**

Executa o G7 e abre a **PR única** da demanda (§12/§18-G7): código e
documentação (`@@FABER_SPECS_DIR@@/`) vão juntos, revisados no mesmo merge.
Pré-condição: G6 aprovado por @@FABER_OWNER_NAME@@ (via `/faber-approve`) e
estado `ready-for-pr`. Merge da PR (G8) é **sempre do Owner, no GitHub** — você
nunca faz merge, salvo o do trunk por contrato (passo 9). Rode tudo no worktree da demanda, na `feature/TASK-XXX`.

1. **Confira os gates** no `state.yaml`: G1–G6 `approved`/`not-applicable`
   (autoaprovação em gate humano é impossível — mas confira). Pendência →
   pare e reporte.
2. **Integre o trunk** na branch da demanda:
   `faber/scripts/evidence.sh TASK-XXX merge-trunk -- bash -c "git fetch origin @@FABER_TRUNK@@ && git merge --no-edit origin/@@FABER_TRUNK@@"`
   Conflitos: resolva respeitando o escopo da demanda; conflito que exige
   decisão de produto → `clarification` com o Owner.
3. **Documentação na própria branch** (depois da integração, para reduzir
   conflito nas specs): invoque o `doc-writer` (Skill `spec-sync`) com o
   contrato mínimo; ele consolida as specs, grava a evidência e o handoff
   (`from_agent: doc-writer`) e commita na branch. Sobrou algo sem commit
   (handoff, evidência)? `git add @@FABER_SPECS_DIR@@ faber/tasks/TASK-XXX && git commit -m "docs(TASK-XXX): consolida specs"`.
   Demanda **sem impacto nas specs** (só scripts da fábrica, spike): não
   invoque; é decisão sua, registrada no passo 7 com `--no-docs "<motivo>"`.
   Handoff com `convention-proposal:` → cite a regra na descrição da PR: o
   merge do Owner é a aprovação (recusada → `git revert` do commit da proposta).
4. **Sanidade pós-integração** (evidência real):
   `faber/scripts/evidence.sh TASK-XXX lint-post-merge -- @@FABER_CMD_LINT@@`
   `faber/scripts/evidence.sh TASK-XXX build-post-merge -- @@FABER_CMD_BUILD@@`
   `faber/scripts/evidence.sh TASK-XXX test-post-merge -- @@FABER_CMD_TEST@@`
   Vermelho → corrija antes de prosseguir (ou regrida com motivo).
5. **Registre o G7:**
   `faber/scripts/gate-set.sh TASK-XXX G7 approved --by cto --evidence "evidence/NN-merge-trunk.log"`
6. **Consolide a descrição da PR** em `faber/tasks/TASK-XXX/pr.md` lendo
   `spec.md`, `review.md`, `decisions.md` e `evidence/` — estrutura
   obrigatória (§18-G7):
   - **O quê** (escopo entregue, ACs) · **Por quê** (problema/valor)
   - **Como testar** (roteiro curto do G6)
   - **Risco & rollback** (do refinamento/migration-safe; migrations citadas)
   - **Documentação** (o que mudou nas specs, ou o motivo do `--no-docs`)
   - **Evidências** (paths dos logs de lint/build/test/e2e/análise estática na
     pasta da demanda) · **Spec:** `faber/tasks/TASK-XXX/spec.md`

   Commite: `git add faber/tasks/TASK-XXX/pr.md && git commit -m "docs(TASK-XXX): descrição da PR"`.
7. **Abra a PR** (registra `pr-open`, publica a branch e só então cria a PR —
   nada é commitado depois dela):
   `faber/scripts/open-pr.sh TASK-XXX --title "tipo(escopo): resumo (TASK-XXX)"`
   (sem impacto nas specs: acrescente `--no-docs "<por que as specs não mudam>"`).
   O gate-check da entrada em `pr-open` exige o handoff do doc-writer gravado
   depois da última entrada em `ready-for-pr`/`developed` **ou** o `--no-docs`
   com motivo; bloqueou → nada foi commitado: resolva e rode de novo
   (reexecutar é seguro). Com `FABER_GH=off` ele imprime `PR=manual`: o Owner
   abre a PR com o `pr.md` ou faz o merge commit. Título sem a palavra "merge"
   (o H1 nega `gh pr` e "merge" na mesma linha).
8. **Reporte ao Owner** (CLAUDE.md §4, *Como falar com o Owner*): link da PR em
   1 linha + lembrete de que o merge (G8, "Create a merge commit") é dele;
   depois do merge, `/faber-approve TASK-XXX G8` fecha a demanda.
9. **Só com `AUTONOMY=on` e `merge.automatic: true` no contrato** (§24): em vez de parar
   no passo 8, vá à raiz e rode `faber/scripts/merge-pr.sh TASK-XXX`; ele confere,
   mergeia no trunk e fecha a demanda. O que fazer com cada saída: `/faber-bypass`.

Mudou algo depois da PR aberta (revisão, conflito)? A documentação é
atualizada na **mesma branch**: volte o estado com motivo
(`transition.sh TASK-XXX in-development --reason "..."`), corrija, siga o
fluxo até `ready-for-pr` de novo e refaça este comando — o doc-writer roda de
novo (a consolidação anterior à volta não vale) e o `open-pr.sh` reusa a PR
aberta.

Sem esse contrato, este comando **sempre para** no passo 8 — o G8 é humano, em
qualquer modo de interação.
