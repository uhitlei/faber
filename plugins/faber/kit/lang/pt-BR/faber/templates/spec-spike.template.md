# Spec — {{TASK-XXX}}: spike — {{pergunta curta}}

<!-- Template: SPIKE / investigação (ARQUITETURA §14). SEM implementação de
     produção — a saída é uma DECISÃO TÉCNICA registrada (mini-ADR). Pode
     gerar demandas filhas. Timebox definido no intake e respeitado: estourou,
     para e registra o que se sabe. -->

| Campo | Valor |
|---|---|
| Demanda | {{TASK-XXX}} |
| Tipo | spike |
| Timebox | {{ex.: 4h \| 1 dia}} |
| Data | {{AAAA-MM-DD}} |

## 1. Pergunta a responder

<!-- UMA pergunta objetiva. Mais de uma pergunta = mais de um spike. -->
{{...}}

## 2. Contexto

<!-- Por que a dúvida existe; o que já se sabe; specs/código relevantes. -->
{{...}}

## 3. Investigação

<!-- O que foi tentado/medido/lido, com evidências reais em evidence/
     (protótipos descartáveis são permitidos; código de produção, não). -->
- {{experimento → resultado → evidence/NN-*.log}}

## 4. Mini-ADR (a saída do spike)

- **Contexto:** {{o problema em 2–3 frases}}
- **Opções consideradas:**
  | Opção | Prós | Contras |
  |---|---|---|
  | {{A}} | {{...}} | {{...}} |
  | {{B}} | {{...}} | {{...}} |
- **Decisão:** {{a opção escolhida e o porquê}}
- **Consequências:** {{o que fica mais fácil/difícil a partir daqui}}
- **Autor/data:** {{cto \| senior-developer}} · {{AAAA-MM-DD}}

<!-- Copiar este mini-ADR para decisions.md da demanda; o doc-writer leva o
     relevante para specs/ na PR da demanda (§15). -->

## 5. Demandas filhas propostas

- {{TASK-YYY: … ou "nenhuma"}}
