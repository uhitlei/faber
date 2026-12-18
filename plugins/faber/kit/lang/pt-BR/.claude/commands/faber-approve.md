---
description: Registra aprovação de gate humano pelo Owner (G1/G6/G8) e destrava a transição correspondente
argument-hint: TASK-XXX <G1|G6|G8>
---

# /faber-approve

Argumentos: **$ARGUMENTS**

Este comando registra a decisão de **@@FABER_OWNER_NAME@@** — G1, G6 e G8 são
exclusivamente dele (CLAUDE.md §1). O CTO **jamais** executa `/faber-approve` por
iniciativa própria; se este comando foi digitado, foi o Owner quem aprovou.

1. Confirme na resposta qual gate está sendo aprovado e para qual demanda;
   se o argumento estiver ambíguo (sem gate ou sem TASK), pergunte.
2. **G1 e G6** — registre (mecânica por script, com autor `@@FABER_OWNER@@`):
   `faber/scripts/gate-set.sh TASK-XXX <gate> approved --by @@FABER_OWNER@@ --evidence "aprovação de @@FABER_OWNER_NAME@@ via /faber-approve em <data>"`
   (o H1 pede confirmação neste comando: confirmar o diálogo É a aprovação.)
3. Destrave a transição do fluxo (§5/§6.2):
   - **G1** → `faber/scripts/transition.sh TASK-XXX in-development`
   - **G6** → `faber/scripts/transition.sh TASK-XXX ready-for-pr`
   - **G8** (merge já feito pelo Owner no GitHub) → **só** o fechamento, da
     raiz do repositório (nunca de dentro do worktree, que é removido):
     `faber/scripts/close-task.sh TASK-XXX`
     **Não** rode `gate-set.sh` nem `transition.sh` no G8: a demanda já está
     em `done` derivado (o `state.yaml` chegou ao trunk em `pr-open` pela PR)
     e nada é commitado depois do merge. O `close-task.sh` confere (fetch) que
     a PR da branch foi mergeada em `@@FABER_TRUNK@@` e que a faxina pode
     rodar; então roda o smoke (`FABER_CMD_SMOKE`, se houver), comenta G8/G9 na
     issue, fecha a issue, move o board para `done` e roda `worktree.sh clean`
     (apaga worktree e `feature/TASK-XXX`, local e remota). Recusa sem alterar
     nada (exit 2) se a PR estiver aberta, se o trunk não estiver em `pr-open`
     (siga a receita que ele imprime) ou se a branch estiver em checkout noutro
     worktree (solte a branch e rode de novo). Exit 3 = sem rede/`gh`,
     reexecute; exit 4 = parcial, reexecute. Com `FABER_GH=off` ele confere o
     merge só pelo git e limpa. Smoke vermelho não reabre a demanda: avise o
     Owner e proponha `/faber-bug` vinculado. Fato observado depois do merge vai
     para a issue (`gh issue comment`). Se `FABER_SONAR=on`, apague também o
     espelho: `faber/scripts/sonar-task.sh delete TASK-XXX`.
4. Se o `gate-check` bloquear a transição, **não force**: reporte as
   pendências listadas e resolva-as primeiro.
5. Reporte o novo estado e a próxima ação do fluxo (CLAUDE.md §4, *Como falar com o Owner*).

## Encadeamento (FABER_INTERACTION)

- **`gates`**: após **G1**, execute `/faber-develop TASK-XXX` e em seguida
  `/faber-validate TASK-XXX` sem parar (pare só no G6). Após **G6**, execute
  `/faber-pr TASK-XXX` (pare no G8). Após **G8**, `close-task.sh` (G8/G9 na
  issue, faxina) e pronto.
- **`step-by-step`**: pare no passo 5 e aguarde o Owner chamar o próximo comando.

Gates do CTO (G2/G4/G5/G7) **não** passam por `/faber-approve` — são registrados
no próprio fluxo com `gate-set.sh ... --by cto` e evidência. O G9 é registrado
na issue pelo `close-task.sh`.
