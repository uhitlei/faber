# Revisão da tela renderizada

Quem usa: `product-designer`, Modo 2. Julgue a **imagem**, não o código nem a
intenção. Sem captura de tela não há aprovação: peça-a ao CTO.

## 1. Quatro olhadas

1. **Miniatura** (a imagem a um quarto do tamanho): o que chama primeiro é o mais
   importante? Os grupos se separam?
2. **Tamanho real, 390 e 1440 px:** alinhamento, corte, sobra, texto estourado, toque.
3. **Dados variados:** repita com nada, com o dobro de itens, com texto longo e em uma
   largura intermediária. Conteúdo sobre a célula vizinha só aparece assim.
4. **Nome coberto:** dá para dizer de que produto é? Bate com o `design.md` e a §9?

## 2. Nota

Uma nota para o conjunto das telas, puxada pela pior. De 0 a 4 em cada eixo (0 ausente, 2 aceitável com falhas, 3 bom, 4 excelente),
com a evidência que a sustenta (arquivo da captura e a região):

| Eixo | Pergunta |
|---|---|
| Direção | Segue a direção aprovada e a assinatura aparece? |
| Hierarquia | A ação e a informação principais ganham em um olhar? |
| Tipografia | Escala, medida e pesos estão intencionais? |
| Espaço e alinhamento | O ritmo é consistente e os grupos são claros? |
| Cor e contraste | Paleta com papel definido e contraste AA? |
| Estados | Carregando, vazio, erro, foco e desabilitado existem e ajudam? |
| Celular | Foi recomposto, com alvo de 44 px e sem rolagem lateral? |
| Texto | Específico, claro e sem dado inventado? |

**Reprova** (`rejected`): qualquer eixo abaixo de 2, soma abaixo de 24 de 32, ou
um bloqueio. Bloqueios: achado `P0`, `slop-found` no script, contraste abaixo de AA na
tarefa principal, tarefa impossível por teclado ou no celular, dado inventado.

## 3. Carga mental

Conte as falhas: foco único, grupos de até 4 itens (salvo lista fixa do domínio), uma decisão por vez, nada a
decorar de outra tela, detalhe só quando pedido. Três ou mais viram achado.

## 4. O achado

Cada um com: captura e região, o que a pessoa sofre, a correção concreta (token,
medida, componente) e a prioridade: `P0` impede a tarefa, `P1` corrige antes do
G5 (ou de mostrar ao Owner, se for protótipo), `P2` melhora, `P3` gosto. "Deixar mais moderno" não é achado. Comece pelo
pior e diga também o que não deve mudar.
