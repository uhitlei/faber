---
name: evidence
description: Gera evidência executada real (evidence/NN-*.log) para gates e handoffs da fábrica — todo comando de validação roda via faber/scripts/evidence.sh. Use sempre que um resultado de comando precisar virar evidência; evidência narrada é inválida.
---

# evidence — evidência executada, nunca narrada

Fonte: `faber/ARCHITECTURE.md` §11 (Skill), §15 (anti-"falsa alegação de
execução"), §17 (handoff sem evidência = inválido), R6 (2 MB).

## Regra de ouro

Evidência é o **arquivo gravado por execução real** — o `gate-check.sh`
confere o arquivo, não a sua narrativa. Output colado de memória, log editado
ou criado à mão = evidência inválida.

## Como usar

```
faber/scripts/evidence.sh <TASK-XXX> <slug> -- <comando> [args...]
```

- Comando composto (`cd`, `&&`, redirecionamento): `... -- bash -c "cd web && @@FABER_CMD_LINT@@"`.
  Sem `| tail`: o log já guarda tudo, a saída já é curta, e o pipe troca o exit code
  do comando pelo do `tail`
  (exceção: o comando E2E `@@FABER_CMD_E2E@@` é chamado **direto**, sem pipe —
  ver Skill `e2e-runner`)
- O exit code do comando é **propagado** — encadeie:
  `evidence.sh TASK-XXX test-run -- @@FABER_CMD_TEST@@ && <próximo passo>`
- `NN` incrementa sozinho; o log sai em `evidence/NN-<slug>.log` com
  cabeçalho (comando, início, fim, duração, exit code) + output integral.
- Saída na conversa: sucesso (exit 0) = só a linha
  `evidência: <log> (exit=0, Ns, N bytes)`; falha = essa linha + as últimas 20
  linhas do log. O resto está no arquivo: leia por busca (Grep, ou Read com
  `offset`/`limit`), nunca o log inteiro.

## Slugs convencionais

`lint`, `build`, `test-run`, `e2e`, `repro`, `teste-depois`,
`db-validation` — descritivos e curtos. O gate G3 usa o log mais recente de
`*lint*`/`*build*`/`*test*` em `evidence/` (gate-check) e ignora `*repro*`:
toda execução que falha de propósito (reprodução do bug, teste de regressão
antes do fix) é gravada com o slug `repro`.

## Regras complementares

1. **Ferramenta indisponível** (serviço fora do ar, rede caída): rode o comando
   mesmo assim via `evidence.sh` — o log da falha É a evidência da
   indisponibilidade. Declare "não executado" no handoff; **jamais** inferir
   resultado.
2. **Log > 2 MB** (R6): o script avisa — não commite; deixe o arquivo fora do
   commit e **referencie o caminho** (ou URL do relatório) no handoff.
3. Um comando = uma evidência. Validações distintas (lint, build, test) geram
   logs distintos — não agrupe num só.
4. Handoffs referenciam os paths dos logs em `evidence:` (§17); handoff sem
   evidência referenciada é rejeitado pelo gate-check.
