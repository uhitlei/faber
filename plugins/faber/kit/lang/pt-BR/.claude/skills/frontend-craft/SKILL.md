---
name: frontend-craft
description: Ofício de frontend da fábrica — direção visual própria por projeto, construção com acabamento e revisão da tela renderizada, para a interface não sair genérica nem com cara de IA. Use no product-designer (direção e revisão) e no frontend-developer (construção), em toda demanda com tela nova, redesenho ou "está feio". Traz o detector ui-slop-check.sh.
---

# frontend-craft — interface com dono, não com cara de IA

Uma tela genérica nasce de decisões que ninguém tomou. Esta skill obriga a
tomá-las antes do código e a **olhar o resultado** antes de entregar.

## Ordem de autoridade

1. O que o Owner pediu ou aprovou (briefing, telas, marca).
2. `@@FABER_SPECS_DIR@@/global/02-DESIGN-SYSTEM.md` (tokens, componentes, §9 direção visual).
3. O `design.md` da demanda.
4. Esta skill. O briefing pode pedir algo que ela recusa: vale o briefing.

**Refinar preserva; redesenhar substitui.** Ajuste em tela existente mantém
identidade, textos e comportamento. Redesenho mantém conteúdo e função e troca
o visual inteiro; nunca fique no meio-termo.

## Modo da superfície

Escolha pela **tela**, não pelo produto (o painel é Operar; a landing do mesmo
produto é Convencer):

| Modo | A pessoa veio | O que manda |
|---|---|---|
| **Convencer** | decidir (landing, preço) | oferta clara em 3 segundos, prova real, uma ação evidente; ousadia vale |
| **Operar** | fazer uma tarefa (app, painel, admin) | familiaridade, densidade certa, estados completos; ousadia aparece como precisão |
| **Ler** | entender (docs, artigo) | medida de linha, hierarquia, navegação |
| **Viver** | ver a obra (portfólio, vitrine) | a obra na frente, a moldura some |

## O que ler

| Momento | Arquivo |
|---|---|
| Definir a direção visual e o `design.md` | `references/direction.md` |
| Construir ou alterar tela | `references/build.md` |
| Revisar a tela renderizada | `references/review.md` |
| Desenhar diagrama ou gráfico | `references/diagrams.md` |

## Cara de IA: recuse por padrão

São padrões que aparecem sem ninguém escolher. Só ficam se o briefing pedir.

- Gradiente roxo/índigo; texto com gradiente; brilho neon; vidro fosco de enfeite.
- Fundo creme + serifa + terracota; quase-preto + um acento ácido.
- Rótulo miúdo em CAIXA-ALTA espaçada acima de todo título.
- Grade de cards iguais (ícone + título + frase) como estrutura; card dentro de card.
- Hero de número gigante com três estatísticas; título centrado sobre três cards.
- 01 / 02 / 03 onde não há sequência; "→" em todo link; "A · B · C" em todo metadado.
- Faixa colorida na lateral de caixa arredondada; o mesmo raio e a mesma sombra em tudo.
- Emoji no lugar de ícone; fonte mono como fantasia de "técnico".
- Uma palavra do título em itálico ou noutra cor.
- A mesma entrada fade-e-sobe em toda seção.
- Texto que serviria a qualquer empresa; número, cliente ou depoimento inventado.

O que tem forma fixa, o script acha:

```bash
faber/scripts/evidence.sh TASK-XXX ui-slop -- faber/scripts/ui-slop-check.sh
```

Sem argumentos, olha os arquivos de interface alterados contra o
`@@FABER_TRUNK@@`; aceita caminhos. Saída: `VERDICT` `clean` |
`clean-with-exceptions` | `slop-found` | `not-executed` (exit 0/0/2/3). Escolha
consciente leva `craft-exception: <motivo>` na linha ou na linha de cima: ela é
**listada** e a revisão julga o motivo. `clean` não quer dizer bonito: o script
não vê layout, hierarquia nem ritmo.

## Fontes

Regras escritas para o Faber a partir do estudo de UI UX Pro Max, Taste Skill e
Diagram Design (MIT), Impeccable (Apache-2.0) e Frontend Design (Anthropic).
Nenhuma delas precisa estar instalada.
