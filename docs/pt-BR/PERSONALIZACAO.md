# Personalização — `faber/config/faber.env` e módulos

A configuração é **uma só** (`faber/config/faber.env`), lida em runtime
pelos scripts (`faber/scripts/lib/config.sh`) e pelos hooks
(`.claude/hooks/faber_config.py`). Os textos dos agentes/comandos são
renderizados uma vez pelo `install.sh` (placeholders `@@FABER_*@@`); se mudar
owner/branches depois, ajuste o `.env` e faça um `grep` pelos textos antigos em
`.claude/` e `CLAUDE.md`.

## Núcleo

| Chave | Efeito |
|---|---|
| `FABER_OWNER` / `FABER_OWNER_NAME` | quem aprova G1/G6/G8 (`gate-set --by <slug>`); também em `_schema.owner` do `state.template.yaml` (renderizado) |
| `FABER_TRUNK` / `FABER_MAIN` | branches protegidas pelo H1; base das demandas; alvo das PRs |
| `FABER_INTERACTION` | `gates` (para só em G1/G6/G8 e dúvidas críticas) ou `step-by-step` |
| `FABER_BYPASS` | `on` (padrão): em sessão `bypassPermissions` H1/H2 nunca abrem diálogo de confirmação — confirmações passam livres ou viram deny; só G1/G6/G8 ainda pedem o Owner. Para desenvolver sem a pergunta do G1, use o contrato do `/faber-bypass` (ARQUITETURA §24). `off`: os hooks ignoram o modo da sessão |
| `FABER_WORKTREES` | `on` = cada demanda em `.claude/worktrees/TASK-XXX` |
| `FABER_GH` / `FABER_GH_REPO` | issues como ID da demanda; `off` = contador local |
| `FABER_BOARD` / `FABER_GH_PROJECT_TITLE` | Projects v2 (opções do campo Status = 9 colunas de §6.1) |
| `FABER_SPECS_DIR` | pasta canônica de specs |
| `FABER_CMD_LINT/BUILD/TEST` | o G3 exige evidência dos três |
| `FABER_SECRET_FILES` | H2 nega edição; H1 pede confirmação em escrita via shell |
| `FABER_PROTECTED_PATHS` | paths/prefixos que nenhum agente edita (gerados, snapshots) |
| `FABER_REFS_DENY` | qualquer comando contendo um destes tokens é **negado** (ex.: ref do projeto de produção) |
| `FABER_REFS_CONFIRM` | comando contendo o token **pede confirmação** (ex.: ref de homologação); em sessão bypass passa livre — o que nunca pode rodar sem ninguém olhando vai em `FABER_REFS_DENY` |
| `FABER_CMDS_DENY` / `FABER_CMDS_CONFIRM` | regex (separadas por ` ;; `) para comandos perigosos da sua stack |

## Módulos opcionais

| Módulo | Chaves | Liga |
|---|---|---|
| **E2E** | `FABER_E2E=on`, `FABER_CMD_E2E`, `FABER_E2E_CMD_REGEX`, `_SUMMARY_REGEX`, `_FAIL_REGEX` | exigência de E2E executado no G5 quando `ui_impact: true` (5 condições no log) |
| **Banco** | `FABER_MIGRATIONS_DIR`, `FABER_MIGRATION_CHECKS` | H2 (imutabilidade de migrations), H3 (termos obrigatórios), Skill `migration-safe`, db-guardian |
| **Ambiente local** | `FABER_LOCAL_ENV=on`, `FABER_CMD_LOCAL_UP/STATUS/RESET/SEED/STOP` | Skill `local-env` (`local-env.sh` com guard de alvo local) |
| **Smoke pós-merge** | `FABER_CMD_SMOKE` (vazio = desligado) | `close-task.sh` roda depois do merge (G8) e informa o resultado na saída e no comentário da issue; nada é commitado; vermelho só avisa (a demanda fecha assim mesmo) |
| **Análise estática** | `FABER_SONAR=on` (+ `install.sh --sonar on`), `FABER_SONAR_PROJECT_KEY` (+ `SONAR_TOKEN`/`SONAR_HOST_URL` por env ou `SONAR_ENV_FILE`) | Skill `sonar-gate` (`sonar-task.sh` publica espelho; `sonar-gate.sh` dá o veredito) |
| **Design System** | `FABER_DESIGN_SYSTEM=on` | Skill `design-system-check` (grep de cor hardcoded — Tailwind). A Skill `frontend-craft` e o `ui-slop-check.sh` são do núcleo e não têm chave |
| **Dashboard** | `FABER_DASHBOARD=on` (+ `install.sh --dashboard on`) | `faber/dashboard/dashboard.sh` (Kanban + telemetria, 127.0.0.1) |

## Economia de contexto

O que vai para a conversa é curto; specs, handoffs e logs de evidência
continuam completos em arquivo.

| Chave | Efeito |
|---|---|
| `FABER_REVIEW_DIFF_EXCLUDE` | padrões extras que o `review-diff.sh` deixa fora do diff de revisão, separados por vírgula (ex.: `*.pb.go,src/generated/**`). Padrão sem `/` vale em qualquer pasta. O arquivo continua no `--stat` e ganha a linha `omitido do diff: <arquivo> (+N −M)`. Lockfiles, `*.min.js`, `*.min.css`, `*.map` e `*.snap` ficam sempre fora. Vazio por padrão |
| `FABER_CONTEXT_WARN_TOKENS` | o H8 (`Stop`) avisa quando a conversa principal passa deste número de tokens, e de novo a cada 50 mil a mais, sugerindo sessão nova e `/faber-resume`. Nunca bloqueia. Padrão `150000`; `0` desliga |

O `.claude/settings.json` também traz `"outputStyle": "Concise"` e
`"bashOutputMaxChars": 10000` (saída de Bash maior vira prévia e o resto vai
para arquivo). Em repositório que já tinha `settings.json`, o instalador só
acrescenta as chaves que faltam: a escolha do projeto prevalece.

**Plugins globais custam contexto em toda sessão.** Cada plugin ligado carrega
skills, agentes e comandos antes da primeira resposta. Medido numa máquina:
12 plugins globais = 39,6 mil tokens na primeira resposta; desligados no
projeto = 22,7 mil. Desligue os que o projeto não usa no `.claude/settings.json`
dele: `"enabledPlugins": {"nome@origem": false}`. O `/faber:doctor` lista os que
continuam ligados; o kit não desliga nada sozinho.

**Quem usa o Ponytail.** O plugin Ponytail injeta as regras dele em todo
subagente por padrão. `PONYTAIL_SUBAGENT_MATCHER` (variável de ambiente: regex
sem distinção de maiúsculas, testada contra o `agent_type` do subagente) escolhe
quais recebem, ex.: `senior-developer|code-reviewer|product-owner|business-analyst`
para valer nos construtores do Faber e não nos agentes de busca só de leitura.
Os agentes do kit já trazem as regras curtas do Ponytail, com ou sem o plugin.

## Via rápida

Demanda pequena e sem risco roda com 2 subagentes em vez de 8 (`ARCHITECTURE.md` §14):
o CTO propõe com `faber/scripts/lane.sh TASK-XXX fast <arquivos> --lines <N>`,
o script decide, e o `transition.sh` mede o diff real de `developed` a
`pr-open`, devolvendo a demanda ao fluxo completo (com G1 de novo) quando ela
cresce. G1, G6 e G8 continuam com o Owner; o review de contexto limpo (G4) fica.

| Chave | Efeito |
|---|---|
| `FABER_FAST_MAX_FILES` | máximo de arquivos no diff real, fora a pasta da demanda. Padrão `3`; `0` desliga a via rápida |
| `FABER_FAST_MAX_LINES` | máximo de linhas, acrescentadas mais removidas, testes inclusos. Padrão `100` |
| `FABER_FAST_DENY_PATHS` | caminhos de risco, separados por vírgula, em minúsculas: `x/` casa prefixo ou pasta `/x/`; o resto é glob no caminho ou no nome. Padrão `*auth*,*autentic*,*login*,*password*,*senha*,*credencia*,*crypt*,*permiss*,*payment*,*pagament*,*billing*,*cobran*,api/,routes/,*.sql,*.proto,*.graphql,openapi*,swagger*,Dockerfile*,docker-compose*,*.tf,infra/,deploy/,terraform/,k8s/,helm/,*secur*,*session*,*jwt*,*csrf*,*secret*,*token*,*cors*,routes.*,controllers/,*.d.ts,.gitlab-ci*,jenkinsfile,.circleci/,azure-pipelines*,bitbucket-pipelines*,.travis.yml,vercel.json,netlify.toml,serverless*`. Soma a uma lista fixa que nenhuma chave tira: `.github/`, `.claude/`, `faber/`, specs globais, `.env*`, `FABER_SECRET_FILES`, `FABER_PROTECTED_PATHS`, `FABER_MIGRATIONS_DIR`, as pastas `migrations/`, `migrate/` e `alembic/versions/`, `schema.prisma`, e manifestos e travas de dependência (inclusive `setup.py`, `setup.cfg`, `pubspec.*`, `podfile*`, `package.swift`, `package.resolved`, `mix.*`, `deno.*`, `.npmrc`, `.yarnrc*`) |

O risco é julgado só pelo caminho, nunca pelo conteúdo do diff.
`FABER_FAST_DENY_PATHS=""` **vazio** cai no padrão (o `lib/config.sh` usa
`:=`): esvaziar a chave não tira a lista. Para mudar, escreva outra lista.
O padrão erra nos dois sentidos (`*auth*` também casa `author`).

Para calibrar os limites, compare o tamanho previsto e o real das demandas
(na raiz do repositório):

```bash
python3 -c "import yaml,glob;[print(p,(yaml.safe_load(open(p)) or {}).get('lane_size')) for p in glob.glob('faber/tasks/*/state.yaml')]"
```

## Guardas: aviso primeiro, bloqueio quando você escolher

Verificação mecânica nova nasce **aviso**. `FABER_GUARDS_BLOCK` (padrão
vazio) lista, separados por vírgula, os slugs que já **bloqueiam**; promover
um é editar o `faber.env` (o H2 pergunta). Variável de ambiente nunca afrouxa
a lista: scripts e hooks leem o valor do `faber.env`.

| Slug | Onde | O que pega |
|---|---|---|
| `secret`, `test-skip`, `test-removed`, `lint-suppress`, `debug-log`, `swallowed-error` | `diff-scan.sh` (G3 e `ready-for-pr`) | nas linhas acrescentadas: segredo (o valor nunca sai), teste pulado sem `TASK-N`/`#N`/URL, menos declarações de teste no total, supressão de lint sem motivo, log de depuração esquecido, catch vazio / `except: pass` |
| `lint-config`, `protected-path`, `guardrail-file` | `diff-scan.sh`; `lint-config` também no H2 | config de lint que já existia (no H2, também hook do git existente); `FABER_PROTECTED_PATHS`, `FABER_SECRET_FILES`, migration antiga, workflow sem unlock; `.claude/settings.json`, `.claude/hooks/*`, `faber.env`, os hooks do git (`.husky/`, `.pre-commit-config.yaml`, `lefthook*`) |
| `diff-scan` | `gate-check.sh` | a varredura não rodou (bloqueia se algum slug do diff estiver na lista) |
| `stale-evidence` | `gate-check.sh` | log de lint/build/test cujo `# tree:` não é o código do disco agora |
| `review-rounds` | `gate-check.sh`, na entrada em `in-development` | 3ª volta de code-review/validation/my-review desde que o Owner aprovou o G1 pela última vez (`gates.G1.at`); ir a `blocked` e voltar não zera |
| `no-verify` | H1 | pular os hooks do git (`--no-verify`, `-n` no commit, `core.hooksPath`, `HUSKY=0`, `SKIP=`…; `git config core.hooksPath` com valor; `chmod -x`, `rm` ou `mv` em `.husky/` ou `.git/hooks/`) |

A varredura lê o diff do merge-base com o trunk até a árvore do disco (com os
não rastreados; nunca `faber/tasks/` nem `.claude/worktrees/`). Arquivo que casa
`FABER_REVIEW_DIFF_EXCLUDE` sai das checagens de conteúdo, não das de caminho.
O `review-diff.sh` põe as linhas `aviso: <slug> <arquivo>:<linha> …` no topo do
diff de revisão numa branch `feature/TASK-N`.

Onde o aviso aparece: o `gate-check.sh` imprime `AVISO[slug]: msg` antes do
`RESULTADO` (`BLOQUEIO: [slug] msg` com o slug na lista); o `transition.sh`
grava `- <iso> TASK-N -> <estado> AVISO[slug]: msg` no `log.md` da demanda,
commita com o `state.yaml` e acrescenta ` · avisos: slug,…` ao comentário da issue.
H1 e H2 liberam a ação, avisam o modelo e gravam `- <iso> AVISO[slug]: msg`
(sem `TASK -> estado`) no `log.md` da branch `feature/TASK-N`; com o slug na
lista, o H1 nega e o H2 pergunta (nega em bypass).

`faber/scripts/diff-scan.sh --report` imprime uma linha por slug,
`<slug> disparou=N persistiu=M`: N demandas cujo `log.md` tem o slug, M em que
ele ainda estava em `-> ready-for-pr` (G6), ou seja, entregue sem corrigir.
**Promova o slug com N ≥ 5 e M = 0.** Linha de hook nunca conta como
persistida: leia-a no `log.md`.

## Adaptar a outra stack

1. Use um perfil de `profiles/` como ponto de partida (`--profile`).
2. Ajuste `FABER_CMD_*` para os comandos reais; o G3 só aceita evidência
   de lint/build/test **executados**.
3. Se o runner de E2E não for Playwright, ajuste os três regex: o do comando
   que executa, o do sumário verde e o do sumário de falha.
4. Se não houver banco, deixe `FABER_MIGRATIONS_DIR` vazio — H3, migration-safe
   e db-guardian ficam inertes.
5. Liste em `FABER_REFS_DENY` qualquer identificador que apareça em
   comandos contra produção (IDs de projeto, hosts). É a regra mais valiosa do H1.
6. Rode `bash .claude/hooks/test-h1-h2.sh` depois de mudar regras — ele usa
   uma config própria de sandbox, então adicione casos seus se quiser cobrir
   os tokens reais (sem colar segredos).

## O que NÃO personalizar

- Prefixo `TASK-`, os 15 estados, os 9 gates, os 10 tipos e a numeração `§N`
  de `faber/ARCHITECTURE.md`: scripts, hooks, agentes e comandos dependem deles.
- A regra "handoff sem evidência = inválido" e "gate humano só pelo owner".

## Onde cada coisa do projeto de origem foi parar

Veja [GUIA-GENERALIZACAO.md](GUIA-GENERALIZACAO.md).
