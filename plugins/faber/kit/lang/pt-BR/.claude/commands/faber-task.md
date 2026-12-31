---
description: Entrada única de demandas da fábrica — classifica o tipo, cria TASK-<issue#> (issue+branch+pasta) e inicia o fluxo
argument-hint: <descrição da demanda em linguagem natural>
---

# /faber-task

Você é o CTO (CLAUDE.md). Demanda recebida de @@FABER_OWNER_NAME@@: **$ARGUMENTS**

Execute nesta ordem — a mecânica é dos scripts, nunca manual:

1. **Classifique o tipo** (ARQUITETURA §14). Slugs válidos: `feature`, `bug`,
   `incident`, `tech-debt`, `security`, `infra`, `database`,
   `docs`, `spike`, `design`. Ambiguidade **crítica** de classificação
   ou de intenção → pergunte a @@FABER_OWNER_NAME@@ antes de criar qualquer
   coisa (parar > avançar com dúvida, §6.2).
2. Derive um **título curto** (≤ 70 chars) da descrição.
3. Crie a demanda:
   `faber/scripts/new-task.sh <tipo> "<título>"`
   (base = `origin/@@FABER_TRUNK@@`. O script cria a issue, a branch
   `feature/TASK-XXX` **num worktree próprio** — `.claude/worktrees/TASK-XXX`;
   a raiz não é tocada —, a pasta com `state.yaml` e move o board. **Trabalhe a
   partir do path impresso em `WORKTREE=…`**: todo passo seguinte roda relativo
   a ele, e o `/faber-resume` reusa esse mesmo worktree. Rodar na raiz é exceção: só
   com `--noworktrees` explicitado por @@FABER_OWNER_NAME@@.)
4. **Discovery, quando houver fontes de negócio**: se a demanda partir de
   transcrições, reuniões, anotações ou discovery ainda não reconciliado, defina
   `discovery.required: true` no state e siga `/faber-discovery` a partir do passo 3,
   sem criar outra demanda. Somente continue à spec com readiness sem bloqueios.
   Fontes novas atualizam o pacote anterior. Demandas técnicas e incidentes
   mantêm o fluxo proporcional existente quando não há discovery de negócio.

   **Via rápida primeiro** (§14; `feature`, `bug` ou `tech-debt` sem tela, rota,
   evento ou campo de API novo e sem dúvida de design): escreva `spec.md` curta
   (objetivo + ACs testáveis) e `refinement.md` só com a análise A (arquivos
   previstos, abordagem, um exemplo a imitar arquivo:linha), declare `ui_impact`, commite `spec.md` e `refinement.md`
   na branch da demanda e rode
   `faber/scripts/lane.sh TASK-XXX fast <arquivos previstos, testes inclusos> --lines <N>`.
   Aceitou: sem PO, QA, designer e análise B. Recusou: siga abaixo (a spec curta
   vira o rascunho).

   **Spec inicial** (§5, §14):
   - Demanda de **negócio** (`feature`/`design`): invoque o subagente
     `product-owner` — contrato mínimo (tipo + paths das specs de feature
     citadas em `@@FABER_SPECS_DIR@@/features/`) — para produzir a `spec.md`
     via Skill `spec-task`. Em paralelo, `qa` (Modo 1) e, se houver impacto
     de UI, `product-designer` (Modo 1): `design.md` e, em tela nova ou redesenho,
     `design-preview.html`.
   - Demanda **técnica** (`tech-debt`/`infra`/`security`/`database`/
     `docs`): o CTO ou o `senior-developer` especifica direto com a
     Skill `spec-task` (PO pulado — §14).
   O que faltar fica em **Dúvidas abertas** — nunca invente regra de negócio.
   Commit do rascunho na branch da demanda.
5. Avance o estado: `faber/scripts/transition.sh TASK-XXX specifying`
6. Se o tipo for `bug`: **não** avance sem reprodução registrada com evidência
   (template). Se `incident`: use o fluxo rápido (§14) com o Owner síncrono.
7. **Reporte** a @@FABER_OWNER_NAME@@ (CLAUDE.md §4, *Como falar com o Owner*): TASK-XXX, tipo e link da
   issue em 1 linha, o path da pasta e as dúvidas abertas que precisam dele
   (agrupadas num único bloco — §20).

## Encadeamento (FABER_INTERACTION em `faber/config/faber.env`)

- **`gates`** (padrão): não pare no passo 7. Siga sozinho até o primeiro gate
  humano: consolide a spec (PO ∥ QA ∥ designer) → `transition.sh TASK-XXX
  refinement` → refinamento duplo (análise A sua + `senior-developer` Modo 1 →
  compare, máx. 2 rodadas; `devsecops` Papel 1; `db-guardian` Modo 1 se banco)
  → declare `ui_impact` no `state.yaml` com o Edit (pelo shell o H1 nega) → se discovery ativo, revise as projeções e execute `requirements-gate.py seal` com a pasta da demanda (skill requirements-readiness) → `gate-set.sh TASK-XXX G2 approved
  --by cto` → `transition.sh TASK-XXX ready-for-dev`. Só então pare e peça o
  **G1** num único batch (CLAUDE.md §4: DoR em 1 linha, path de `refinement.md`,
  path do `design-preview.html` para o Owner abrir, se houver,
  riscos e trade-offs que pedem decisão). Dúvida
  crítica no caminho → `clarification` e pare (é a exceção que sempre para).
  Via rápida aceita: `specifying → ready-for-dev` direto (sem `refinement` e sem
  G2, que o `lane.sh` marcou `not-applicable`) e peça o G1 dizendo "via rápida"
  e o tamanho previsto (arquivos e linhas).
  **Modo autônomo ligado** (§24): o G1 não é parada nem fim de turno.
  Antes dele, cite na `spec.md` os REQ que ela atende e compare-a com o PRD, linha a
  linha: decisão já tomada (nome, arquivo, regra) não muda, nem para caber na via rápida.
  Registre-o `--by contract --delivery <entrega>`, faça `transition.sh TASK-XXX
  in-development` e, no mesmo turno, execute `/faber-develop` e `/faber-validate` até
  o G6. Resumo parcial ao Owner no meio do caminho é parada: não faça.
- **`step-by-step`**: pare no passo 7 e aguarde o ok de @@FABER_OWNER_NAME@@
  para cada fase seguinte (spec → refinamento → G1).
