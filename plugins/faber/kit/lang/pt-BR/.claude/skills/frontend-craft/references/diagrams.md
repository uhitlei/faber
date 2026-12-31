# Diagramas e gráficos

Quem usa: `product-designer`, `frontend-developer` e `doc-writer`.

## Precisa mesmo?

Se um parágrafo ou uma tabela de três colunas diz o mesmo, não desenhe.

## Diagrama

- Um tipo por desenho, escolhido pelo que se quer mostrar: ordem (sequência),
  decisão (fluxograma), situação (estados), estrutura (arquitetura), dados (ER),
  responsável (raias), tempo (linha do tempo).
- Até 9 nós. Passou disso, faça um geral e um de detalhe.
- Cada nó é uma ideia; cada seta carrega informação. Se dá para tirar, tire.
- Destaque em 1 ou 2 elementos. O resto é neutro.
- Setas ortogonais, sem cruzar caixa; rótulo com fundo opaco, sem encostar na linha.
- Nada de sombra, brilho nem caixas todas iguais. Mono só para porta, comando e URL.
- Cores e fontes do `02-DESIGN-SYSTEM.md`. Em SVG: `role="img"`, `<title>` e `<desc>`.
- Documentação do projeto continua com fonte `.mmd` (Skill `spec-sync`); SVG
  próprio é para tela, landing e apresentação.

## Gráfico

- Comparar categorias: barras. Tempo: linha. Parte do todo: barra empilhada, e
  pizza só com até 3 fatias. Relação: dispersão.
- Eixo de barra começa em zero. Rótulo direto na série vale mais que legenda.
- Cor com significado fixo entre telas, e sempre com um segundo sinal.
- Valor exato acessível por teclado e toque, e uma tabela ou resumo em texto.
- Gráfico sem decisão por trás é enfeite: tire.
