---
description: Modo autônomo — levanta o que falta com o Owner, monta o contrato de autonomia e, depois do "pode ir", desenvolve sem perguntar
argument-hint: "[status|off]"
---

# /faber-bypass

Você é o CTO. Argumento: **$ARGUMENTS**. Regras: ARQUITETURA §24.

**`status`** → `faber/scripts/autonomy.sh status` e a fila do `/faber-status`; resuma.
**`off`** → `faber/scripts/autonomy.sh stop`; termine o passo atual e pare.

**Sem argumento** — antes do "pode ir" pergunte tudo; depois dele, nada.

1. **Modo da sessão.** O modo exige `bypassPermissions`. Se a sessão estiver em
   outro, diga a @@FABER_OWNER_NAME@@ como abrir em bypass; o levantamento pode seguir,
   mas não execute o passo 6. Comando nenhum muda o modo da sessão.
2. **Requisitos.** Trabalhe numa branch própria (`faber/autonomy`, saída de
   `origin/@@FABER_TRUNK@@`; na fundação, a `faber/bootstrap`). Peça brainstorm, BRD,
   PRD, arquitetura e telas que já existam e siga `/faber-init --mode discovery`: tudo
   vira fonte do pacote `faber/bootstrap/requirements/`. Só termina com completude ≥ 95
   **e nenhuma pergunta, conflito ou hipótese aberta**, nem de prioridade baixa. O 95 é
   índice de completude, não chance de acerto.
3. **Levantamento.** Feche cada tema com pergunta e opções, agrupadas num batch por
   rodada; não suponha resposta, registre cada uma como fonte de decisão:

   | Tema | Fechado quando |
   |---|---|
   | Negócio | problema, público, regras e o que fica de fora |
   | Produto | requisitos com critério de aceite testável |
   | Técnica | stack, dados, integrações e limites decididos |
   | Telas | `provided`, `free` ou `none` (abaixo) |
   | Ambiente | a máquina, confirmada por @@FABER_OWNER_NAME@@ e testada (abaixo) |
   | Testes | unitário, E2E, carga (com meta), segurança, banco e conexão: exigido ou dispensado com motivo |
   | Entregas | o que entra na V1 (MVP) e nas seguintes |
   | Merge | `merge.automatic`: o Faber mergeia em `@@FABER_TRUNK@@` com tudo verde, ou só @@FABER_OWNER_NAME@@ |
   | Contas e segredos | serviços externos; segredo só pelo **nome** da variável, nunca o valor |

   - **Telas:** se há interface, peça as telas. Não existem? Sugira criar no Figma ou no
     Stitch e entregue a lista delas, com o que cada uma precisa ter; espere. Se a
     resposta for "faça como quiser", grave `free`: o `product-designer` decide e
     ninguém pergunta de novo.
   - **Ambiente:** pergunte, com estas palavras: *"Posso usar esta máquina para instalar
     o que precisar, ou há outra na rede para eu trabalhar?"* Confirme a resposta antes
     de usar. Outra máquina entra pelo alias do `~/.ssh/config` (nunca IP, usuário ou
     chave no contrato); pergunte se é **dedicada** (nada mais nela: posso apagar tudo)
     ou compartilhada (só a pasta do projeto). Sem ambiente, o modo não liga. Verifique
     acesso, Docker, espaço e portas, e pergunte como o Owner vai abrir a homologação.
   - **Comandos:** rode lint, build e teste do `faber.env`. O que falhar por configuração
     errada vai corrigido para `config` no contrato: depois do "pode ir" o `faber.env`
     não muda mais.
4. **Contrato.** Rode `requirements-gate.py seal` em `faber/bootstrap`, copie
   `faber/templates/contract.template.yaml` para `faber/autonomy/contract.yaml` e
   preencha só com o que foi respondido.
5. **Conferência.** `faber/scripts/autonomy.sh check` lista tudo o que falta. Cada
   BLOQUEIO volta ao passo 2 ou 3; nunca preencha um campo só para passar.
6. **"Pode ir".** Commite o pacote de requisitos na branch, mostre o resumo do `check` e
   pergunte se pode ir. Só com o sim explícito rode
   `faber/scripts/autonomy.sh start --by @@FABER_OWNER@@` (o H1 pede confirmação: o
   diálogo é a aprovação). Ele aplica `config`, commita o contrato e ativa. Abra a PR
   dessa branch e peça o merge: demanda criada antes dele não tem o contrato.
7. **Desenvolver.** Crie as demandas da V1 com `/faber-task` e siga cada uma até o ponto
   em que ainda depende do Owner. O G1 é por contrato:
   `faber/scripts/gate-set.sh TASK-XXX G1 approved --by contract --delivery V1`.
   Dúvida no caminho: decida pelo contrato e pelos requisitos e registre em
   `decisions.md`. Depois do G6, siga o `/faber-pr` até o merge. Se nenhum dos dois responde, a demanda vai a `blocked` com o motivo e
   a próxima começa; nunca pare a fila por uma demanda.

**Merge** (só com `merge.automatic: true`): da raiz, `faber/scripts/merge-pr.sh TASK-XXX`.
BLOQUEIO por algo que você resolve dentro da demanda (branch atrás, CI vermelho): corrija e
refaça; o resto fica para o Owner, com o motivo. Exit 3: espere o CI
(`gh pr checks <n> --watch`) e reexecute; exit 4: reexecute. `smoke: FALHOU` → nada novo é
mergeado até a correção entrar; se ela falhar, `merge-pr.sh TASK-XXX --undo --reason "..."`
abre a PR que desfaz a demanda, e o merge dela é do Owner.

**Ainda para no Owner nesta versão:** G6, `workflow-unlock.sh` e a PR que o `merge-pr.sh`
recusar. Diga isso antes do "pode ir". Merge na branch de produção é sempre do Owner.

**Limites, por código:** com o modo ligado, H1/H2 negam SSH, cópia e Docker para
máquina fora do contrato, e a edição do contrato e do `~/.ssh`. "Esta máquina" não tem
isolamento: mexa só no projeto e nas dependências dele. Um deny não se contorna.
