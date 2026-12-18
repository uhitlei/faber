---
description: Estado consolidado de uma demanda (ou de todas) lido do disco e do GitHub — nunca da memória da sessão
argument-hint: "[TASK-XXX]"
---

# /faber-status

Argumento (opcional): **$ARGUMENTS**

Tudo é lido **agora, do disco e do `gh`** — o que não está lá não aconteceu.

**Sem argumento (visão geral):**
1. `git fetch -q origin @@FABER_TRUNK@@` e `faber/scripts/effective-state.sh --all`
   (uma linha por demanda, com o estado **efetivo**: `DERIVED=yes` = `pr-open` no
   trunk, PR mergeada, `done`). Das que não estão em `done`/`cancelled`, leia
   `faber/tasks/TASK-*/state.yaml`: tipo, última entrada do `history`, bloqueio
   (se houver).
2. Destaque a **fila de @@FABER_OWNER_NAME@@** (batching, §20): demandas
   paradas em gate humano — `ready-for-dev` aguardando G1, `my-review`
   aguardando G6, `pr-open` (estado efetivo, não derivado) aguardando G8 — com
   o link de cada issue. `done` derivado com a issue ainda aberta: aponte
   `/faber-approve TASK-XXX G8` (o `close-task.sh` fecha).
3. Se `faber/bootstrap/CONTEXT.md` tiver `status: pending`, diga que o
   bootstrap da fábrica ainda não foi concluído (`/faber-init`).

**Com TASK-XXX:**
1. `state.yaml`: estado efetivo (`effective-state.sh TASK-XXX`), bloqueio,
   últimas 3 transições do `history`, tabela dos 9 gates
   (status/aprovador/evidência), `ui_impact`. Em `done` derivado, G8/G9 ficam
   `pending` no arquivo: o registro deles está na issue.
2. `faber/scripts/board.sh status <issue#>` (coluna real + labels; no-op se
   `FABER_GH=off`).
3. `gh issue view <issue#> --comments` (últimos 3 comentários) — se `FABER_GH=on`.
4. Handoff de maior prefixo numérico em `handoffs/` (se existir):
   `suggested_next_action` e `open_issues`.
5. Divergência entre as projeções (state × board × issue)? Aponte e sugira
   reconciliar via `board.sh` — `state.yaml` é a fonte de verdade (§6.1);
   `done` derivado com issue fechada e board em `done` não é divergência (§6.3).

Formato: tabela curta + no máximo 5 linhas de prosa com a próxima ação; handoff
e log entram por path, nunca colados (CLAUDE.md §4).
