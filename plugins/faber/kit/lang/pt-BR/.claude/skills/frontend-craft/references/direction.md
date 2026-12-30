# Direção visual

Quem usa: `product-designer`, Modo 1. Saída: `design.md` e, em superfície nova ou
redesenho, `design-preview.html`.

## 1. Já existe direção?

Leia `02-DESIGN-SYSTEM.md` §9 e as telas vizinhas no código.

- **Existe:** siga-a. Seu trabalho é aplicar, não reinventar; vá ao passo 5.
- **O Owner pediu redesenho:** a direção antiga sai. Fica só o que ele escolheu e
  ainda vale (marca, cor, fonte); o resto passa pelos passos 2 a 4.
- **Não existe** (seção ausente, com `{{...}}`, ou só a biblioteca crua): crie-a
  pelos passos 2 a 4. Biblioteca de componentes no padrão de fábrica **não** é direção.

## 2. O assunto antes do estilo

Responda em uma linha cada, com fatos da spec e do PRD:

- O que é, para quem, e qual a **única** tarefa principal da tela?
- Onde e como a pessoa usa (balcão ao sol, plantão à noite, celular no ônibus)?
  Isso decide claro ou escuro, densidade e tamanho, não a moda da categoria.
- Que materiais, objetos, documentos e palavras são **deste** assunto?
- Como são os três concorrentes ou pares? O que todos fazem igual?
  Sem acesso à web, responda pelo que conhece e marque como não verificado.

Fato que falta e muda a direção vira dúvida ao Owner; nunca invente.

## 3. Três direções, uma escolhida

Esboce três direções **diferentes na estrutura**, não na cor. Descarte a primeira
que veio se ela serviria a outro produto do mesmo ramo. Para a escolhida, defina:

- **Cor:** 4 a 8 valores com nome e papel (fundo, superfície, texto, texto
  secundário, ação, estados). Tire do assunto. Uma cor domina; o acento é raro.
- **Tipografia:** uma família bem usada ou duas claramente distintas, escolhidas
  para este projeto, com escala, pesos e licença. Operar: escala fixa, razão
  1,125 a 1,2. Convencer: contraste grande de tamanho.
- **Layout:** alinhamento, grade e ritmo em uma frase e um esboço ASCII para
  celular e desktop.
- **Assinatura:** **um** gesto memorável ligado ao assunto. O resto fica quieto.
- **Recusas:** o que esta direção não faz.

No modo Operar, a direção empresta só cor, tipo, densidade e a assinatura; a
navegação e os controles continuam os que a pessoa já conhece.
Isso protege o hábito (nomes, lugares, gestos), não o molde: menu lateral, fileira de
cartões e tabela são escolhas, e outra estrutura vale quando serve melhor à tarefa.

## 4. Prova de não ser genérica

Cubra o nome do produto. Se a tela serve a qualquer concorrente, refaça a parte
que falhou e registre o que mudou. Confira também a lista "Cara de IA" da skill.

## 5. O `design.md`

1. Modo da superfície e tarefa principal.
2. Direção: referência à §9 ou a proposta nova do passo 3, com as duas descartadas
   em uma linha cada. O `spec-sync` grava a §9 e os tokens no fechamento.
3. Fluxo e hierarquia: o que se vê em primeiro, segundo e terceiro lugar.
4. Componentes: existentes a reusar (com path) e novos, com o porquê.
5. Estados: carregando, vazio, erro, sucesso, sem permissão, texto longo, lista enorme.
6. Celular: o que recompõe (não só o que empilha) em 390 px.
7. Textos reais dos títulos, botões, vazios e erros.
8. Movimento: o que anima, por quê, e a versão com movimento reduzido.

## 6. O `design-preview.html`

O Owner aprova melhor vendo. Um arquivo só, sem rede nem build, com a primeira
dobra em conteúdo real, os tokens propostos em `:root` e o botão, o campo e um
estado vazio ou de erro. Funciona em 390 e 1440 px. É rascunho de direção: o
`frontend-developer` não copia o código dele para o produto.

Fonte que já está no repo entra embutida (`data:`). Se ainda não está, use a reserva
mais parecida e escreva no `design.md` que a prévia não mostra a fonte final.

Capture pela seção "Olhe antes de entregar" de `build.md`, com a URL
`file://<path absoluto>`, e corrija o pior defeito antes de mostrar ao Owner.
