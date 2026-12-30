# Construção

Quem usa: `frontend-developer` (e o `product-designer`, só a última seção). Entrada: `design.md` e `02-DESIGN-SYSTEM.md`.

## Antes de escrever

- Ache no repo o componente, o token e a tela mais parecida. Reuse.
- Token que falta entra na fonte de tokens, com nome de papel (`surface-raised`),
  nunca solto no componente.
- Comece pelo conteúdo real e pelo celular.

## Piso de acabamento

**Tipografia**
- Corpo a partir de 16 px; nada abaixo de 12 px. Linha de texto entre 65 e 75 caracteres.
- Entrelinha perto de 1,5 no corpo e 1,1 em título grande. `text-wrap: balance` em título.
- Hierarquia por tamanho **e** peso, com degraus visíveis. Algarismos tabulares em tabela e valor.
- Fonte hospedada no projeto, com `font-display: swap` e fallback de métrica parecida.

**Espaço**
- Uma escala só. Junto o que é do mesmo grupo, longe o que não é; mais espaço
  acima do título do que abaixo.
- Agrupe por espaço e alinhamento antes de pôr borda, e por borda antes de pôr card.
- Raio e sombra seguem a hierarquia: elemento interno tem raio menor que o externo.

**Cor**
- Só tokens. Contraste 4,5:1 no texto e 3:1 em texto grande, ícone e borda de campo.
- Texto secundário sobre fundo colorido puxa a cor do fundo; não use cinza.
- Estado nunca depende só da cor: some ícone ou texto.
- Tema escuro é redesenhado (superfície mais clara sobe), não invertido.

**Componentes**
- Todo interativo tem: normal, hover, foco visível, pressionado, desabilitado, carregando, erro.
- Alvo de toque de 44×44 px, com 8 px entre vizinhos.
- Campo com rótulo visível, erro ao lado do campo dizendo como resolver, e o que
  a pessoa digitou preservado.
- Carregando com esqueleto do formato final. Vazio que ensina o próximo passo.
- Ícones de um conjunto só, no mesmo traço. Botão só de ícone tem nome acessível.
- Use o nativo: `<dialog>`, `popover`, `<details>`, `<input type="date">`. Modal é a
  última opção.

**Movimento**
- 150 a 250 ms, saída desacelerada, animando a propriedade certa; nunca `all`.
- Mostra o que mudou. No máximo um momento ensaiado por página, só em Convencer e Viver.
- `prefers-reduced-motion` vai direto ao resultado.

**Texto da interface**
- O botão diz o que acontece ("Salvar alterações") e mantém o nome até o aviso final.
- Fale a língua de quem usa, não a do sistema. Erro diz o que houve e como sair.
- Nunca invente número, cliente, depoimento ou recurso; use amostra marcada como amostra.

**Desempenho**
- Imagem com dimensões declaradas, formato moderno e carga tardia fora da primeira dobra.
- Nada empurra o layout depois de carregar.

## Olhe antes de entregar

Suba a aplicação e capture a tela em celular e desktop:

```bash
mkdir -p faber/tasks/TASK-XXX/screens
faber/scripts/evidence.sh TASK-XXX screens -- bash -c 'for w in 390,844 1440,900; do npx playwright screenshot --full-page --viewport-size=$w "<url>" "faber/tasks/TASK-XXX/screens/<tela>-${w%,*}.png" || exit 1; done'
```

Tela com barra fixa: tire também sem `--full-page`, que a desenha no meio da imagem.

Abra cada imagem com o Read e compare com o `design.md`. Corrija o pior
defeito, capture de novo e pare quando não houver defeito que você apontaria no
trabalho de outra pessoa. Teste com nada, com o dobro de itens e com texto longo. Olhe também um estado que não seja o feliz e, se houver, o tema escuro (`--color-scheme dark`).
Projeto sem Playwright: use a ferramenta de captura dele; sem nenhuma, registre
"não executado" no handoff. Nunca descreva uma tela que você não viu, e não
instale dependência só para isso.
