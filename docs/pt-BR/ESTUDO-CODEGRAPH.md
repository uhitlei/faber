# Estudo: o CodeGraph e o que dele cabe no Faber

Escrito em 2026-11-29 a partir de dois levantamentos: o código do CodeGraph
(`colbymchenry/codegraph`, v1.6.5, commit `e7a44dd` do mesmo dia, clonado e lido)
e o kit do Faber (v2, branch `main`). Nada foi instalado nem executado: os
números de desempenho abaixo são do autor do CodeGraph, não nossos.

Cada afirmação sobre o CodeGraph traz uma marca:

- **[V]** verificado no código ou na documentação do repositório;
- **[A]** alegado pelo autor (benchmark próprio, não reproduzido por nós);
- **[I]** inferido por nós; precisa de spike antes de virar código.

**Resumo honesto.** O CodeGraph é bom no que se propõe, e o autor mede com
mais cuidado que a média. Mas ele foi otimizado para *uma sessão de pergunta e
resposta sobre arquitetura*, e o Faber é outra coisa: um orquestrador de
longa duração, subagentes com toolset fechado e um worktree por demanda. Na
forma em que se instala por padrão, ele **daria respostas do branch errado**
para os nossos agentes (§3.1). Vale como **módulo opcional e consultivo**,
depois de um spike, e nunca como gate. Algumas ideias dele valem mais do que a
ferramenta e podemos copiá-las já, sem dependência nenhuma (§5).

---

## 1. O que é o CodeGraph

Um índice local do código para agentes de IA. Um kernel em Rust usa
tree-sitter para extrair símbolos (funções, classes, métodos) e arestas
(chamadas, imports, herança) de cerca de 20 linguagens, e grava tudo num SQLite
com busca FTS5 em `.codegraph/codegraph.db` [V]. Um watcher do sistema
operacional reindexa o arquivo salvo depois de 2 s de silêncio [V].

Expõe duas superfícies:

| Superfície | O que oferece | Quem alcança |
|---|---|---|
| Servidor MCP (`codegraph serve --mcp`) | **uma** ferramenta listada, `codegraph_explore`: código-fonte literal dos símbolos relevantes, caminhos de chamada entre eles e raio de impacto, numa chamada só. As outras (`node`, `search`, `callers`, `callees`, `impact`, `files`, `status`) existem, mas ficam escondidas por padrão [V] | só o agente principal recebe as instruções do MCP [V] |
| CLI (`codegraph …`) | `explore`, `query`, `callers`, `callees`, `impact`, `affected` (testes afetados por arquivos alterados), `cycles` (sai com código 1 se houver import circular), `files`, `status`, todos com `--json` [V] | qualquer agente com Bash, inclusive subagentes |

O instalador (`npx @colbymchenry/codegraph`) escreve a config MCP do agente, um
bloco entre marcadores `<!-- CODEGRAPH_START -->` / `<!-- CODEGRAPH_END -->` no
`CLAUDE.md`/`AGENTS.md` (para os subagentes aprenderem o comando de shell) e
`mcp__codegraph__*` na lista de permissões do Claude Code [V]. Não indexa
nada sozinho: `codegraph init` é por projeto [V].

**Maturidade.** MIT, criado em janeiro de 2026, ~79 mil estrelas e ~5,3 mil
forks, PR nº 3540 aberto no dia deste estudo, CHANGELOG de 556 KB [V].
Releases publicados por CI com proveniência npm e atestações SLSA desde julho
de 2026 [V]. A velocidade é um ponto a favor e também um risco: a interface
muda rápido, e a própria documentação manda reindexar após cada upgrade [V].

### 1.1 Os números, lidos com cuidado

O README afirma, em 7 repositórios públicos e 4 execuções por braço, com
Opus 4.8: **88% menos chamadas de ferramenta, 53% mais rápido, 62% menos tokens,
44% mais barato e zero leituras de arquivo** [A]. Três ressalvas que o próprio
autor publica, e que contam a favor dele:

1. **A pergunta era de arquitetura** ("como o X funciona?"), uma por repo. Não
   é implementação nem revisão, que são o grosso do trabalho no Faber. O
   documento de adoção do autor admite que, *durante a implementação*, os
   agentes continuam usando Read e grep mesmo com o CodeGraph disponível
   (`docs/design/agent-codegraph-adoption.md`) [V].
2. **O contexto residente fica maior, não menor.** Em sessões de vários turnos,
   o CodeGraph deixa **cerca de 80% mais contexto de recuperação ocupado** no fim
   da sessão (VS Code: 67k contra 18k tokens) [A]: a resposta é densa e fica na
   janela. Para uma sessão longa (o nosso CTO), isso pesa.
3. **Uma medição antiga de tokens tinha bug** (lia só o último turno) e o autor
   marcou os números afetados como não verificados [V]. Ele também descobriu
   que, sem bloquear a CLI, o braço "sem CodeGraph" a usava escondido em 26 de
   28 execuções, e refez tudo com esse bloqueio [V].

A cobertura do grafo (arquivos com ao menos um dependente resolvido) vai de
74% (Django) a 100%, conforme a linguagem e o framework [A]. Despacho dinâmico,
reflexão e injeção de dependência ficam fora. Por isso o raio de impacto é
**uma estimativa estática, não uma prova**.

### 1.2 "100% local", com asterisco

Nenhum código sai da máquina. Mas a **telemetria anônima vem ligada por
padrão** (comandos usados, linguagens, versão, SO, um UUID aleatório) e o
servidor MCP consulta o GitHub uma vez por dia para ver se há versão nova [V].
Desliga com `CODEGRAPH_TELEMETRY=0` ou `DO_NOT_TRACK=1` [V]. Não é grave, mas
o slogan não conta tudo, e o Faber, que trata fonte externa como dado e não
como ordem, deve desligar isso por padrão se um dia integrar a ferramenta.

---

## 2. Onde o CodeGraph encosta no Faber

| Ponto do Faber | Hoje | O que o CodeGraph poderia dar | Valor |
|---|---|---|---|
| `existing-repo`, Etapa 1 e 4 (`bootstrap/modes/existing-repo.md`) | subagente `Explore` mapeia domínios, rotas, entidades | `codegraph files --format package --json`, nós `route` de 20+ frameworks, `cycles`: **fatos extraídos por script**, gravados com `evidence.sh` | **alto**: encaixa em "tudo que vier do código é fato" e em "sem LLM onde um script resolve" |
| `senior-developer` (Opus): "Grep antes de criar" | Grep/Glob/Read | `codegraph explore` / `callers` antes de criar ou mudar | médio: é o agente mais caro, mas é justamente na implementação que o ganho medido é menor |
| `code-reviewer` (Opus, contexto limpo): consultas **cirúrgicas** permitidas | Grep/Read de um call site, listado no `review.md` | `codegraph impact <símbolo>` / `callers`: a consulta cirúrgica ideal, e o comando entra no cabeçalho para auditoria | **alto**: mira a revisão no raio de impacto sem varrer o repo |
| `devsecops` | Grep por padrões sensíveis | `callers` de funções sensíveis (auth, crypto, queries) | médio |
| `db-guardian` | migrations SQL | SQL e migrations não estão entre as linguagens; o grafo vê o ORM, não o schema | baixo |
| PO, QA, designer, doc-writer, business-analyst | specs, testes, docs | pouco ou nada | baixo |
| G3 (lint/build/test com evidência) | suíte inteira | `affected` escolheria um subconjunto de testes | **negativo como gate** (§4) |
| Risco R1 (cota do Opus) | §20 do ARCHITECTURE | menos chamadas e leituras nos agentes Opus | real, mas não medido no nosso tipo de carga |

---

## 3. Atritos concretos (lidos no código, não supostos)

### 3.1 Worktree dentro do checkout principal = índice emprestado do branch errado

O `worktree.sh` do Faber cria cada demanda em
`$MAIN_ROOT/.claude/worktrees/TASK-XXX` (linha 41). O CodeGraph acha o índice
subindo diretórios até o `.codegraph/` mais próximo, e o próprio
`src/sync/worktree.ts` descreve **exatamente** este caso: um worktree sob
`.claude/worktrees/<nome>/` herda em silêncio o índice do checkout principal,
"normalmente de outro branch", e os símbolos novos do worktree ficam
invisíveis [V]. O CodeGraph só **avisa** (`worktreeMismatchWarning`), não
corrige [V].

Consequência: sem tratamento, o `senior-developer` da TASK-42 consultaria o
código do trunk enquanto edita o branch da tarefa. Saídas possíveis, todas a
medir no spike:

- `codegraph init` em cada worktree no `worktree.sh open` (custo: indexação
  completa por demanda; o autor fala em ~100 s para 27 mil arquivos [A]);
- copiar o `.codegraph/` do principal e rodar `codegraph sync` (a reconciliação
  por tamanho, mtime e hash existe [V]; que ela funcione bem após cópia é [I]);
- e `codegraph uninit --force` no `worktree.sh close`.

Cada worktree com índice próprio sobe seu próprio daemon de escrita (um por
projeto [V]). Com várias demandas em paralelo, são vários processos de watch [I].

### 3.2 O servidor MCP nasce na pasta da sessão principal

O CTO é a sessão principal e roda no checkout principal. O servidor MCP sobe
com a raiz dessa sessão [V]. Mesmo que cada worktree tenha índice, a ferramenta
MCP responderia pelo trunk, a menos que o agente passe `projectPath` a cada
chamada [V]. Somado ao contexto residente maior (§1.1), **o MCP no CTO é a
pior parte da integração**. A CLI rodada *dentro do worktree* é a que
acerta o branch.

### 3.3 Os subagentes do Faber não enxergam o MCP

Todos os nove agentes declaram `tools:` explicitamente (ex.: `code-reviewer`:
`Read, Grep, Glob, Bash, Write`). Com lista explícita, ferramentas MCP só
entram se forem nomeadas ali [I: comportamento do Claude Code, a confirmar no
spike]. Para eles o caminho é a CLI via Bash, o que exige:

- liberar no `settings.json` **só os subcomandos de leitura** (`codegraph explore *`,
  `impact *`, `callers *`, `callees *`, `affected *`, `files *`, `status*`,
  `cycles*`);
- negar no H1, ou deixar em `ask`, os que alteram estado ou a máquina (`install`,
  `uninstall`, `uninit`, `index --force`, `upgrade`, `telemetry on`);
- conferir o comportamento sob `bypassPermissions`, em que o H1 nega o que
  pediria confirmação.

### 3.4 "Confie no resultado, não verifique com grep" contra "evidência, não alegação"

As instruções que o CodeGraph injeta pedem ao agente que trate a saída como já
lida e **não reconfirme com grep** [V]. É um bom conselho para economizar
tokens e o oposto do princípio central do Faber. Um raio de impacto estático,
com cobertura de 74–100% e uma janela de defasagem após cada edição, não pode
fundamentar a aprovação de um gate.

### 3.5 Choque com a decisão D2 da v3

O `PLANO-MULTIPLATAFORMA.md` (D2) escolheu Python para o motor justamente
para não exigir Node. O CodeGraph vem com Node embutido ou exige Node ≥ 20 [V].
Como módulo opcional, detectado por `command -v codegraph`, não fere a D2;
como requisito, feriria.

### 3.6 `CLAUDE.md` com dois donos

O instalador do Faber preserva um `CLAUDE.md` anterior como seção 9; com
`--force`, sobrescreve (`install.sh`, linhas 272–278). Se o CodeGraph for
instalado depois do Faber, um `--force` apaga o bloco dele sem aviso; se for
antes, o bloco vai parar na seção 9, o que funciona, mas fica feio. Na v3, com
`AGENTS.md` como constituição (D5), o bloco iria para o `AGENTS.md`. Não quebra
nada, mas o `/faber:update` precisa respeitar blocos de terceiros entre
marcadores.

---

## 4. O que **não** incorporar

1. **Nada de gate baseado no grafo.** Rodar só os testes de `codegraph affected`
   no G3 trocaria evidência executada por estimativa estática: um teste ligado
   por injeção de dependência ou por rota dinâmica ficaria de fora sem que ninguém
   soubesse. O G3 continua rodando `FABER_CMD_TEST` inteiro. O `affected` pode,
   no máximo, servir ao *dev* como retorno rápido antes da suíte completa.
2. **Nada de dependência obrigatória.** Módulo `off` por padrão, como o Sonar.
3. **Nada de MCP no CTO como caminho principal** (§3.2).
4. **Nada de grafo próprio.** Escrever um indexador é outro produto; se o
   módulo não se pagar no spike, a resposta é não integrar, não reinventar.
5. **`cycles` como ratchet: por ora, não.** Encaixaria no princípio de
   ratchet (bloquear só ciclo **novo** contra o trunk), mas exige índice do trunk
   e do branch em toda demanda. Fica para depois do spike, se o custo de
   indexação por worktree for baixo.

---

## 5. Ideias do CodeGraph que valem por si (sem instalar nada)

Estas são, sinceramente, o melhor do estudo: baratas e coerentes com os nossos
princípios.

| # | Ideia | Como fica no Faber | Esforço |
|---|---|---|---|
| I1 | **Medir em vez de afirmar.** Harness A/B headless (`claude -p`), mediana de N execuções, braço de controle sem contaminação, métrica de contexto residente além de tokens | O Faber afirma "Opus só onde o erro é caro" e "contexto mínimo", mas não mede. O dashboard já lê telemetria dos transcripts: falta um `faber eval` que rode a mesma demanda em duas configurações e compare tokens, chamadas, tempo e gates que passaram | médio |
| I2 | **Blocos entre marcadores** no arquivo de instruções, com remoção limpa | O Faber passa a escrever a constituição entre `<!-- FABER_START -->`/`<!-- FABER_END -->` e o `/faber:update` troca só o que está dentro, preservando blocos de terceiros (CodeGraph e outros). Resolve §3.6 e simplifica a "seção 9" | pequeno |
| I3 | **Release verificável** | O `release.yml` já gera `.sha256`. Falta `actions/attest-build-provenance` no zip e o `bootstrap.sh` (que roda via `curl \| bash`) conferir o checksum antes de instalar. Documentar `gh attestation verify` no INSTALL | pequeno |
| I4 | **Detectar estado emprestado** | O caso de §3.1 vale para qualquer ferramenta que procure config subindo diretórios. Um item no `/faber:doctor`: "há `.codegraph/` (ou similar) no checkout principal e não no worktree?" | pequeno |
| I5 | **Uma ferramenta forte em vez de um menu** | O autor mediu que agentes erram menos com uma ferramenta do que com oito [A]. Vale como critério ao desenhar a CLI `faber` da v3 (§5.3 do plano): poucos verbos com saída completa | nenhum (critério de design) |

---

## 6. Proposta: módulo `FABER_CODEGRAPH` (só depois do spike S6)

Se o spike aprovar, o desenho mínimo é este:

```text
faber.env          FABER_CODEGRAPH="off"          # on = usa a CLI se estiver no PATH
                   (o módulo exporta CODEGRAPH_TELEMETRY=0 e CODEGRAPH_NO_UPDATE_CHECK=1)
worktree.sh open   → codegraph init --yes --local-only no worktree (ou cópia + sync, conforme S6)
worktree.sh close  → codegraph uninit --force
settings.json      → allow só dos subcomandos de leitura; H1: ask/deny dos que alteram estado
scripts/impact.sh  → git diff --name-only <trunk>...HEAD | codegraph affected --stdin --json
                     + codegraph impact dos símbolos alterados, gravado via evidence.sh em
                     faber/tasks/TASK-XXX/evidence/impact.* (o handoff passa o path, não o conteúdo)
code-reviewer      → lê impact.* como *mapa* da revisão; consultas cirúrgicas com
                     `codegraph callers/impact`, listadas no cabeçalho do review.md
senior-developer   → "se houver .codegraph/ no worktree, use `codegraph explore` antes de Grep";
                     o veredito do G3 continua vindo da suíte inteira
existing-repo      → Etapa 1 ganha os slugs `grafo-arquivos`, `grafo-rotas`, `grafo-ciclos`
                     (evidence.sh); o Explore fica só para o que o grafo não cobre
/faber:doctor      → versão do codegraph, índice do worktree presente, telemetria desligada
testes             → casos no test-h1-h2.sh para os subcomandos liberados e negados
```

Tudo é consultivo: se a CLI não estiver no PATH, o módulo registra "não
executado" (princípio *stop rather than guess*) e a fábrica segue como hoje.

### Spike S6: antes de qualquer código

| Pergunta | Como medir | Critério |
|---|---|---|
| Quanto custa indexar por worktree? `init` vs. cópia + `sync` | 3 repos reais (um pequeno, um médio, o fork Habblaud), cronometrado | `open` não passa de +30 s no repo médio |
| O índice do worktree reflete o branch? | criar símbolo só no branch; `codegraph explore` no worktree e no principal | acha no worktree; o aviso de mismatch aparece no principal |
| Subagente com `tools:` explícito vê o MCP? | `claude --debug` com um agente mínimo | decide entre "só CLI" e "nomear a ferramenta MCP no `tools:`" |
| Ganho real na nossa carga | mesma demanda (TASK de implementação + review), 4 execuções com e 4 sem o módulo; tokens, chamadas e tempo por agente, via telemetria do dashboard | adotar se os agentes Opus caírem ≥ 25% em tokens **e** nenhum gate regredir |
| O reviewer acha mais ou menos? | mesmas 4 revisões, achados comparados às cegas | não acha menos |
| Interação com H1 e `bypassPermissions` | casos novos no `test-h1-h2.sh` | todos verdes |

Se o ganho medido ficar abaixo do critério, a conclusão honesta é **não
integrar** e ficar só com as ideias da §5, que se pagam sozinhas.

---

## 7. Recomendação

1. **Agora, sem dependência:** I2 (marcadores) e I3 (release verificável), que
   são pequenos e corrigem fragilidades reais do Faber; I4 entra junto no
   `doctor`.
2. **Em seguida:** I1, o harness de medição. Ele serve para o S6 e para todas as
   decisões de custo que o Faber toma hoje por convicção.
3. **Depois, condicionado ao S6:** o módulo `FABER_CODEGRAPH`, opcional,
   consultivo, só CLI nos subagentes, índice por worktree e telemetria desligada.
4. **Nunca:** grafo como gate, MCP como caminho principal do CTO, dependência
   obrigatória de Node.

---

## Fontes

- Repositório: <https://github.com/colbymchenry/codegraph> (README, `TELEMETRY.md`,
  `src/sync/worktree.ts`, `src/sync/git-hooks.ts`, `src/installer/instructions-template.ts`,
  `src/mcp/server-instructions.ts`, `docs/benchmarks/answer-directly-vs-explore-agent.md`,
  `docs/benchmarks/residual-context-occupancy.md`, `docs/design/agent-codegraph-adoption.md`),
  lidos no commit `e7a44dd`.
- Documentação: <https://colbymchenry.github.io/codegraph/>
- Faber: `plugins/faber/kit/shared/faber/scripts/worktree.sh`, `kit/lang/pt-BR/.claude/agents/*.md`,
  `kit/lang/pt-BR/faber/bootstrap/modes/existing-repo.md`, `kit/lang/pt-BR/faber/ARCHITECTURE.md` §13-bis, §20, §21,
  `plugins/faber/install.sh`, `docs/pt-BR/PLANO-MULTIPLATAFORMA.md` (D2, D5).
