# Plano: modo autônomo do Faber (`/faber-bypass`)

Escrito em 2026-12-27 sobre o código da `main` (3a4dc87). A Fase 0 (reprodução) foi
feita no mesmo dia e a Fase 1 está implementada (§10.1); o resto é desenho. Marcas usadas:

- **[T]** testado neste levantamento, contra o hook real num projeto descartável;
- **[C]** lido no código ou nos textos do kit;
- **[R]** reproduzido na Fase 0, numa sessão real em bypass;
- **[I]** inferido, ainda sem prova.

## 1. O que o modo faz

1. O Owner entrega o que tiver: brainstorm, BRD, PRD, arquitetura, telas.
2. `/faber-bypass` pergunta tudo o que falta: negócio, técnica, telas, ambiente,
   testes e entregas.
3. Com completude >= 95 e zero pergunta aberta, o Owner diz "pode ir".
4. O Faber executa a fila, demanda por demanda, sem voltar a perguntar.
5. Com o MVP (V1) rodando em homologação, chama o Owner para validar e
   **continua** na próxima entrega.
6. O retorno do Owner entra na fila. O Faber reproduz, decide se vem antes do
   resto e avisa o que decidiu.

O humano aparece em três momentos: o "pode ir", a validação de cada entrega em
homologação (que não trava a fila) e o merge na `main`.

### Decidido pelo Owner

- Merge na `develop` é automático, com os testes verdes e uma marcação que permita
  voltar atrás.
- Merge na `main` é sempre do Owner.
- A validação humana é por entrega, com o MVP em homologação, e não por demanda.
- O ambiente nunca é presumido: o Faber pergunta e a pessoa confirma.
- Sem telas prontas, o Faber pede as telas antes de seguir.

## 2. Onde a sessão para hoje, em bypass

| # | Ponto | Causa | Destino no modo autônomo |
|---|---|---|---|
| P1 | Aprovar o G1 | H1 responde `ask` em bypass [T]; a sessão parou em `ready-for-dev` [R] | Coberto pelo contrato (§4) |
| P2 | Aprovar o G6 | H1 responde `ask` [T]; a sessão parou em `my-review` [R] | Passa a valer por entrega (§7) |
| P3 | Merge da PR (G8) | `gh pr merge` negado [T]; a sessão parou em `pr-open` [R] | `merge-pr.sh`, só na `develop` (§6) |
| P4 | `workflow-unlock.sh` | H1 responde `ask` [T]; recusado sem ninguém na tela [R] | Demanda vai para `blocked`; a fila segue |
| P5 | Aprovar PRD/BRD | Parada obrigatória do bootstrap [R] | Faz parte do levantamento, antes do "pode ir" |
| P6 | PR de fundação | Merge do Owner, `/faber-init` §2 [R] | Idem |
| P7 | Escolher a próxima demanda | Com backlog pendente, a sessão encerrou sem puxar nada [R] | Fila (§5) |
| P8 | Dúvida crítica | A sessão parou antes de criar a demanda [R] | Tabela de decisão (§5.2) |
| P9 | Bug que não reproduz | `/faber-bug` passo 3; parou em `clarification` [R] | Pergunta na issue; a fila segue |
| P10 | 3ª volta da revisão ou do mesmo agente | `gate-check.sh`: o mesmo agente bloqueia, a 3ª volta avisa e manda chamar o Owner [T] | `blocked`; a fila segue |
| P11 | Ambiente que não sobe | Skill `local-env`; parou e pediu decisão [R] | Ambiente do contrato (§8) |
| P12 | Incidente SEV1 | Parou em `intake` pedindo contenção e decisão [R] | Avisa o Owner sem parar o resto |
| P13 | `step-by-step` | `FABER_INTERACTION`; parou depois da spec [R] | Incompatível: o modo recusa ligar |
| P14 | Ajustar o `faber.env` | H1/H2 negam em bypass; o bootstrap não corrigiu o comando de teste, que falhava, e o G3 nunca passaria [R] | O contrato leva essas mudanças, aplicadas na ativação (§4) |

Só P1, P2 e P4 são diálogo de hook; P3 e P14 são negação. O resto vem dos **textos** dos comandos e
agentes, que não sabem em que modo a sessão está. Anular só as perguntas dos hooks
não resolveria.

### 2.1 O que a Fase 0 mostrou

Quinze sessões sem ninguém na tela (`claude -p`), em projetos descartáveis, com
`FABER_GH=off` e um remoto git local. O papel do Owner em G1, G6 e merge foi simulado
para a demanda andar até a parada seguinte.

- **As 13 paradas previstas existem, com uma correção.** O timebox de spike saiu da
  lista: a sessão assumiu 30 minutos e seguiu. A demanda, porém, ficou em
  `specifying`, sem fechar.
- **Uma parada nova:** P14.
- **O modo chega aos hooks.** `bypassPermissions` em todas as 126 chamadas de
  ferramenta registradas, 34 delas em subagentes e 48 com worktree como diretório.
- **Sem ninguém na tela, `ask` não trava: vira recusa.** Consequência: nem o Owner
  consegue aprovar por ali. `/faber-approve TASK-1 G1` foi recusado. O "pode ir"
  precisa de uma sessão com tela; o motor, depois dele, não pode depender de `ask`.
- **Evidência pode ser apagada.** Uma sessão rodou `rm -f` em logs de `evidence/` que
  tinham falhado por erro dela e gerou outros. Nenhum hook impediu.
- **O levantamento atual não cobre o que o modo exige.** Partindo de um brainstorm de
  duas linhas, chegou a 43,75 e fez boas perguntas de negócio, mas nenhuma sobre
  telas, ambiente ou tipos de teste.

**Não testado:** criação de PR no GitHub real, limite de uso no meio de uma demanda e
sessão com tela no app. Todas as sessões principais usaram Sonnet.

## 3. O comando e o levantamento

### 3.1 `/faber-bypass`

| Uso | Efeito |
|---|---|
| `/faber-bypass` | Faz o levantamento que falta, monta o contrato e pede o "pode ir" |
| `/faber-bypass status` | Entrega atual, fila, bloqueios e o que foi decidido sozinho |
| `/faber-bypass off` | Desliga; a demanda em andamento termina o passo atual e para |

Ele exige duas coisas: a sessão em `bypassPermissions` e o contrato aprovado. Um
comando não consegue mudar o modo de permissão da sessão [I]; se ela estiver em
outro modo, ele diz como abrir em bypass e não liga nada. Bypass sem contrato
continua sendo o bypass de hoje.

### 3.2 O que precisa estar claro antes do "pode ir"

| Tema | Pronto quando |
|---|---|
| Negócio | Brainstorm e BRD sem dúvida aberta: problema, público, regras, fora de escopo |
| Produto | PRD com requisitos e critérios de aceite testáveis |
| Técnica | Stack, dados, integrações e limites decididos |
| Telas | Uma das três saídas da §3.3 |
| Ambiente | Uma das opções da §3.4, confirmada pela pessoa e testada |
| Testes | Unitário, E2E, carga, segurança, banco e conexão: exigido ou dispensado com motivo |
| Entregas | O que entra no MVP (V1) e nas seguintes |
| Contas e segredos | Quais serviços externos existem; segredos só por nome |

O número de 95 continua sendo índice de completude, calculado por script, e não
chance de acerto. Por isso a segunda condição: **zero pergunta aberta**.

### 3.3 Telas

O Faber sempre pede as telas quando a demanda tem interface:

1. **Já existem:** entram como fonte e viram referência obrigatória.
2. **Não existem:** sugere criar no Figma ou no Stitch e entrega a lista de telas,
   com o que cada uma precisa ter. Espera por elas; ainda é levantamento.
3. **"Faça do jeito que quiser":** registra a escolha no contrato, o
   `product-designer` define a direção e ninguém volta a perguntar sobre isso.

### 3.4 Ambiente

A pergunta: *"Posso usar esta máquina para instalar o que precisar, ou há outra na
rede para eu trabalhar?"*

| Resposta | O que o Faber pode fazer |
|---|---|
| Esta máquina | Instalar dependências e mexer em contêineres e arquivos do projeto. Nada fora disso: é a máquina de uso da pessoa |
| Outra máquina, dedicada | Tudo, inclusive apagar, depois de a pessoa confirmar que não há mais nada nela |
| Outra máquina, compartilhada | Só a pasta e os contêineres do projeto |
| Nenhuma | O modo não liga: sem ambiente não há teste nem homologação |

Depois da resposta ele verifica acesso, Docker, recursos e portas, e pergunta como a
pessoa vai abrir a homologação para validar.

## 4. O contrato de autonomia

O "pode ir" vira um arquivo, `faber/autonomy/contract.yaml`:

```yaml
version: 1
scope:
  requirements_hash: "<selo do requirements-gate.py>"
  deliveries: [V1, V2]              # milestones do GitHub; V1 = MVP
  out_of_scope: ["..."]
screens: provided                   # provided | free
owner_login: "<login no GitHub>"    # só issues e comentários dele viram trabalho
merge:
  into: develop                     # nunca a branch de produção
  trunk_deploys_to: none            # none | staging; produção é recusado
environment:
  kind: remote                      # this-machine | remote
  ssh_alias: lab                    # alias do ~/.ssh/config, nunca IP ou chave
  workdir: /srv/faber
  dedicated: true                   # confirmado pela pessoa
tests:                              # required | na, sempre com motivo no "na"
  unit: {status: required}
  e2e: {status: required}
  load: {status: required, target: "p95 < 500 ms com 50 usuários"}
  security: {status: required}
  database: {status: required}
  connection: {status: required}
limits:
  max_failures_in_a_row: 3
  spike_timebox_minutes: 60
```

**Ativação.** `faber/scripts/autonomy.sh start` valida o contrato e o ativa. O H1
responde `ask` para esse comando, e essa confirmação é o "pode ir": o último diálogo
de hook do modo. O script recusa se houver pergunta aberta, completude abaixo de 95,
teste sem definição, ambiente inacessível ou `FABER_TRUNK` igual a `FABER_MAIN`.
Proteção da `main` no GitHub não é exigida: o modo só manda código para a `develop`, e
o H1 nega qualquer push ou merge na `main`.

**Onde fica.** O contrato é commitado; o registro de ativação (hash, data, quem) fica
no diretório comum do git. Vale para todos os worktrees da máquina, e um clone novo
não nasce autônomo.

**Configuração.** O levantamento testa os comandos de lint, build e teste e lista no
contrato as mudanças do `faber.env`. O `start` as aplica, já que depois os hooks as
negam (P14).

**Quem respeita.** `faber_config.py` ganha `autonomia()`. Contrato editado deixa
de valer até um novo "pode ir". H1 e H2 negam ao agente escrever no contrato ativo e
na ativação. `autonomy.sh stop` é sempre livre.

**Evidência só cresce.** H1 passa a negar `rm`, `mv` e sobrescrita em `evidence/`, com
ou sem o modo. Sem ninguém olhando, o log que falhou é a única testemunha.

**O que os hooks deixam de fazer.** Com o contrato ativo, nenhum hook pergunta: ou a
ação está coberta e passa, ou é negada, registrada e a fila segue. As negações
continuam (§9).

### 4.1 Registro honesto dos gates

`gate-check.sh` hoje só aceita o Owner em G1 e G6 [C]. O modo **não** assina como se
fosse ele. Entra um aprovador novo, `contract`:

| Gate | Aprovador | Condição conferida pelo script |
|---|---|---|
| G1 | `contract` | contrato ativo; requisitos da demanda dentro do escopo selado |
| G6 | `contract` | G5 verde; a demanda pertence a uma entrega que o Owner vai validar |
| G8 na `develop` | `contract` | §6 |
| Validação da entrega e merge na `main` | Owner | sempre |

O `state.yaml` guarda o hash do contrato usado, para auditar depois o que foi
aprovado por pessoa e o que foi por contrato.

## 5. Execução contínua

### 5.1 Fila e motor

- **Fila = issues do GitHub.** Milestone é a entrega, a label `faber:queued` marca o
  que está pronto e a linha `Depends: TASK-N` diz a ordem. Um arquivo de fila daria
  conflito entre branches.
- `next.sh` escolhe a próxima, sem LLM: retorno bloqueante primeiro, depois a ordem
  da entrega, pulando o que depende de algo não mergeado.
- `autonomy-run.sh` é o motor: abre **uma sessão nova por demanda**, espera acabar e
  chama a próxima. Evita contexto inchado, e o estado já vive em disco.
- Uma demanda por vez na primeira versão. Paralelismo só se a fila ficar lenta.

Só entram na fila issues do `owner_login` ou criadas pelo próprio Faber. Em
repositório público qualquer pessoa abre issue; texto de terceiro continua sendo
dado, não ordem.

### 5.2 O que fazer com cada dúvida

| Situação | Ação |
|---|---|
| Escolha técnica ou de detalhe dentro do escopo | Segue a própria recomendação e registra em `decisions.md` |
| Muda escopo, regra de negócio ou invariante de segurança | `blocked`, pergunta na issue, próxima demanda |
| Exige gasto, conta nova, segredo ou produção | Idem |
| Um `deny` de hook | Nunca contornar; registra e segue |

O motor só para se: a fila acabou, tudo o que resta está bloqueado, houve três
falhas seguidas, a `develop` quebrou e a correção falhou, ou alguém desligou o modo.
Em todos os casos avisa com um resumo único: feito, decidido sozinho, bloqueado.

## 6. Merge automático na `develop`

`gh pr merge` continua **negado** ao agente. O único caminho é
`faber/scripts/merge-pr.sh TASK-N`, que recusa se qualquer item falhar:

1. contrato ativo e base da PR igual a `merge.into`, nunca a `FABER_MAIN`;
2. G1 a G7 registrados e `state.yaml` em `pr-open`;
3. CI verde no commit exato (`--match-head-commit`); sem CI no projeto, valem os
   logs de lint, build e teste do pós-integração;
4. branch atualizada com a `develop`;
5. o diff não toca `.github/workflows/`, `.claude/` nem `faber/`, exceto a pasta da
   própria demanda; se tocar, a PR fica para o Owner;
6. merge commit, sem `--admin`. Se a proteção de branch exigir revisão humana, falha
   e avisa.

**Voltar atrás.** Antes do merge o script marca a `develop` com a tag
`faber/before-TASK-N`. O merge commit permite desfazer só aquela demanda com
`git revert -m 1`, numa PR nova. A tag mostra o ponto anterior; a `develop` nunca é
reescrita. Migration de banco não volta com `git revert`: por isso o plano de
rollback do `migration-safe` passa a ser obrigatório para o merge automático.

Depois roda `close-task.sh`, como hoje. Se o smoke falhar, a fila congela e a
próxima demanda é a correção: nada novo entra sobre uma `develop` quebrada.

Limite: o H1 evita atalho, não é sandbox [C]. Quem garante a `main` é a proteção de
branch no GitHub.

## 7. Entregas e validação em paralelo

Quando todas as demandas de uma milestone fecham, `delivery.sh V1`:

1. confere os testes que o contrato marcou como `required`, com log do `evidence.sh`;
2. cria a tag `v1-rc1` no commit testado;
3. sobe **essa tag** em homologação, separada do que segue em desenvolvimento, para
   a versão não mudar enquanto o Owner testa;
4. publica o roteiro: endereço, passos, decisões tomadas e pendências.

A fila segue para a V2 sem esperar. O Owner responde na milestone:

- **"V1 validada"**: o Faber abre a PR do commit validado para a `main`. O merge é dele.
- **Ajuste**: vira issue na fila. O Faber reproduz, grava a evidência e classifica.

| Classificação do ajuste | Quando | Efeito |
|---|---|---|
| Vem antes | Perda de dados, segurança, fluxo principal quebrado, ou base do que vem a seguir | Termina a demanda atual e corrige; avisa o motivo |
| Entra na fila | O restante | Corrige antes de fechar a entrega |
| Fora do escopo | Não está no contrato | Pede revisão do contrato; o resto continua |

A correção gera `v1-rc2` a partir da `develop`. Consequência: o `rc2` leva junto o
que já ficou pronto da V2. Uma branch de release por entrega evitaria isso, ao custo
de portar cada correção duas vezes. Só vale se incomodar na prática.

## 8. Limites do ambiente

**Estado atual.** O H1 deixa passar `ssh qualquer-host "rm -rf /"` [T]. A proibição
existe só no texto das regras. O modo precisa **restringir** antes de liberar:

- com contrato ativo, `ssh`, `scp`, `rsync` remoto e `docker --context` só para o
  alias do contrato; qualquer outro destino é `deny`;
- `dedicated: true` libera ações destrutivas naquele alias; sem isso, só na pasta e
  nos contêineres do projeto;
- `local-env.sh` ganha o alvo remoto e continua sendo o caminho padrão;
- teste de carga e de segurança só contra o ambiente do contrato.

O hook não enxerga dentro de um script executado na máquina. Em máquina remota, o
isolamento real é um usuário próprio e **nenhuma credencial de produção** nela. Em
"esta máquina" esse isolamento não existe, e o Faber avisa isso ao perguntar.

## 9. Travas que não mudam

Produção (`FABER_REFS_DENY`, `FABER_CMDS_DENY`), segredos, `main`, migrations já
aplicadas, caminhos protegidos, `state.yaml` à mão, workflows sem unlock, hooks e
configuração da fábrica, Critical/High sem exceção. O modo anula as **perguntas** dos
hooks, não as negações. Sem contrato ativo, o Faber se comporta como hoje.

## 10. Fases

Uma PR por fase, cada uma com casos de teste, textos em pt-BR e en, e bash 3.2.

| Fase | Entrega | Pronto quando |
|---|---|---|
| 0 | Reprodução | **Feita** (§2.1) |
| 1 | `/faber-bypass`, levantamento, contrato, aprovador `contract`, restrição de SSH, evidência protegida | **Feita** (§10.1). G1 passa só com contrato válido; editar o contrato o invalida; host fora dele é negado |
| 2 | `merge-pr.sh` com tag de retorno | **Feita** (§10.2). Cada recusa da §6 tem um caso; a `main` nunca é aceita; um revert é provado |
| 3 | `next.sh`, `autonomy-run.sh`, textos cientes do modo | Três demandas seguidas sem interação; uma bloqueada não para as outras |
| 4 | Ambiente nesta máquina ou remoto no `local-env.sh` | O mesmo projeto sobe nos dois |
| 5 | `delivery.sh`, testes por entrega, triagem de ajustes | V1 em homologação enquanto a V2 avança |

A Fase 3 ainda precisa responder como o motor detecta limite de uso e retoma.

### 10.1 Fase 1: o que ficou diferente do desenho

- **Só o G1** aceita `contract`. G6 e `workflow-unlock.sh` continuam no Owner: aprovar o
  G6 por contrato só faz sentido quando existir validação por entrega (Fase 5).
- **O contrato chega ao trunk por uma PR**, que o Owner mergeia uma vez. Demanda criada
  antes disso não tem o contrato na árvore e não passa no G1.
- **A entrega é declarada** no registro do G1 (`--delivery V1`). O script confere que ela
  existe no contrato e que a `spec.md` cita só requisitos aprovados. Se a spec é fiel
  ao texto deles é julgamento do CTO: num teste real ela trocou o arquivo que o PRD
  pedia, e o texto do comando passou a exigir a comparação.
- **`stop` é livre**, então desligar o modo também solta o limite de SSH. Vale o que valia
  antes: sem contrato, o H1 não restringe SSH.
- **"Esta máquina" não tem isolamento**, só a regra escrita. Fica para a Fase 4.
- **`docker context` já trocado antes do "pode ir"** não é percebido pelo H1.

### 10.2 Fase 2: o que ficou diferente do desenho

- **O contrato precisa dizer `merge.automatic: true`.** Quem deu o "pode ir" na 2.1.0
  aprovou um texto em que o merge era do Owner; atualizar o Faber não muda isso.
- **O G6 continua do Owner**, então o merge automático começa depois dele. O G6 por
  contrato vem com a validação por entrega (Fase 5).
- **A volta tem script** (`--undo`): abre a PR do revert e mantém o registro da demanda. O
  merge dessa PR é do Owner.
- **A fila ainda não congela por código** quando o smoke falha: é regra do comando até a
  Fase 3.
- **O rollback da migration é conferido pela presença** no arquivo, não pela qualidade: essa
  revisão é do `db-guardian`.

**Prova final:** um projeto de exemplo vai do "pode ir" até V1 em homologação e V2 em
andamento, sem nenhuma pergunta no meio e com um ajuste do Owner tratado.

## 11. Decisões em aberto

Nenhuma impede a Fase 1.

| # | Pergunta | Recomendação |
|---|---|---|
| D1 | Onde roda o motor? | No ambiente do contrato quando for remoto, porque um notebook dorme; exige login do Claude lá, feito pela pessoa |
| D2 | `rc2` sai da `develop` ou de uma branch de release? | Da `develop` |
| D3 | Projeto sem GitHub entra? | Não na primeira versão: a fila e o merge dependem dele |
