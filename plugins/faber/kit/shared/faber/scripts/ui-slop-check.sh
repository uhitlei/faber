#!/bin/bash
# =============================================================================
# ui-slop-check.sh — acha no código os sinais de interface genérica (zero LLM).
# Skill frontend-craft; usado pelo frontend-developer e pelo product-designer.
#
# Só pega o que tem forma fixa no texto; layout, hierarquia e ritmo são da
# revisão da tela renderizada (references/review.md da Skill).
#
# Uso: ui-slop-check.sh [arquivo|dir ...]
#   sem args → arquivos de interface ALTERADOS vs <remote>/<trunk>.
#   `craft-exception: <motivo>` na linha ou na linha de cima = exceção LISTADA
#   (nunca escondida); sem motivo, não vale.
#
# Saída = CHAVE=VALOR + exit: 0 limpo · 2 achados · 3 not-executed.
# =============================================================================
set -u
# shellcheck source=lib/config.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/config.sh"
faber_require_install

nao_executado() { echo "VERDICT=not-executed"; echo "REASON=$1"; exit 3; }
command -v python3 >/dev/null 2>&1 || nao_executado "python3 ausente"

if [ "$#" -eq 0 ]; then
  RAIZ=$(git rev-parse --show-toplevel 2>/dev/null) || nao_executado "sem args e fora de um repositório git"
  cd "$RAIZ" || nao_executado "não consegui entrar em $RAIZ"
  # merge-base contra a árvore de trabalho: pega também o que ainda não foi commitado
  BASE=$(git merge-base "$FABER_REMOTE/$FABER_TRUNK" HEAD 2>/dev/null) \
    || nao_executado "sem merge-base com $FABER_REMOTE/$FABER_TRUNK (a ref existe e foi buscada? §15)"
  LISTA=$(git -c core.quotePath=false diff --name-only --diff-filter=d "$BASE" \
    && git -c core.quotePath=false ls-files --others --exclude-standard) || nao_executado "git diff falhou"
  set --
  while IFS= read -r f; do
    case "$f" in ""|faber/*|.claude/*) ;; *) set -- "$@" "$f" ;; esac
  done <<EOF
$LISTA
EOF
fi

python3 - "$@" <<'PY'
import os, re, sys

MARCACAO = (".tsx", ".jsx", ".vue", ".svelte", ".astro", ".html")
ESTILO = (".css", ".scss", ".sass", ".less")
PULA_DIR = {"node_modules", "dist", "build", "coverage", "vendor"}
PULA_ARQ = re.compile(r"\.(test|spec|stories)\.|\.min\.")
I = re.I
# (id, extensões, padrão, o que fazer)
REGRAS = [
    ("gradient-text", None, re.compile(r"\bbg-clip-text\b|background-clip:\s*text", I), "texto com gradiente: use peso ou tamanho"),
    ("ai-purple", None, re.compile(r"\b(from|via|to)-(purple|violet|indigo|fuchsia)-\d+|gradient\([^;]*#(667eea|764ba2|8b5cf6|7c3aed|6366f1|a855f7)", I), "gradiente roxo padrão: tire a cor do assunto"),
    ("stock-palette", None, re.compile(r"#(f4f1ea|faf9f5|d97757)\b", I), "creme/terracota de fábrica: use a paleta da direção"),
    ("eyebrow", None, re.compile(r"\buppercase\b[^\"'`]*\btracking-(wide|\[)|\btracking-(wide|\[)[^\"'`]*\buppercase\b"), "rótulo em caixa-alta espaçada: apague ou escreva normal"),
    ("side-stripe", None, re.compile(r"\bborder-[lse]-(4|8|\[)|border-(left|inline-start):\s*[3-9]px", I), "faixa lateral: use borda inteira, fundo ou ícone"),
    ("glow", None, re.compile(r"shadow-\[0_0_[1-9]|box-shadow:\s*0(px)?\s+0(px)?\s+[1-9]\d+px", I), "brilho neon: sombra tem deslocamento, ou sai"),
    ("hard-shadow", None, re.compile(r"shadow-\[[1-9]\d*px_[1-9]\d*px_0|box-shadow:\s*[1-9]\d*px\s+[1-9]\d*px\s+0(px)?\s+[^\d\s]", I), "sombra dura deslocada: só se a direção pedir"),
    ("transition-all", None, re.compile(r"\btransition-all\b|transition(-property)?:\s*all\b", I), "anime a propriedade que muda, não todas"),
    ("numbered-marker", MARCACAO, re.compile(r">\s*0[1-9]\s*[./]?\s*<"), "01/02/03: só quando há sequência de verdade"),
    ("emoji-icon", MARCACAO, re.compile("[\U0001F300-\U0001FAFF\u2728\u26A1\u2705\u274C\u2B50]"), "emoji como ícone: use o conjunto de ícones do projeto"),
    ("filler", MARCACAO, re.compile(r"lorem ipsum|\bjo(hn|ane) doe\b|\bjane doe\b|\bacme\b", I), "conteúdo de mentira: use texto real ou amostra marcada"),
    ("focus-removed", None, re.compile(r"^(?!.*\bfocus(-visible|-within)?:(ring|border|outline-(?!none|hidden))).*\boutline-none\b|outline:\s*(none|0)\s*(;|\}|$)", I), "foco apagado: deixe um foco visível"),
    ("zoom-blocked", MARCACAO, re.compile(r"user-scalable\s*=\s*(no|0)|maximum-scale\s*=\s*1\b", I), "não bloqueie o zoom"),
]
EXCECAO = re.compile(r"craft-exception:\s*(\w.*)")


def arquivos(alvos):
    for a in alvos:
        if os.path.isdir(a):
            for raiz, dirs, nomes in os.walk(a):
                dirs[:] = sorted(d for d in dirs if d not in PULA_DIR and not d.startswith("."))
                for n in sorted(nomes):
                    yield os.path.join(raiz, n)
        else:
            yield a


achados, excecoes, n, erros = [], [], 0, []
for f in arquivos(sys.argv[1:]):
    ext = os.path.splitext(f)[1].lower()
    if os.path.exists(f) and (ext not in MARCACAO + ESTILO or PULA_ARQ.search(os.path.basename(f))):
        continue
    try:
        with open(f, encoding="utf-8", errors="replace") as fh:
            linhas = fh.read().splitlines()
    except OSError as e:
        erros.append(f"{f}: {e.strerror}")
        continue
    n += 1
    for i, linha in enumerate(linhas):
        exc = EXCECAO.search(linha) or (i and EXCECAO.search(linhas[i - 1]))
        for rid, exts, rx, dica in REGRAS:
            if (exts is None or ext in exts) and rx.search(linha):
                if exc:
                    excecoes.append(f"{f}:{i + 1}: [{rid}] {exc.group(1).strip()[:120]}")
                else:
                    achados.append(f"{f}:{i + 1}: [{rid}] {dica} | {linha.strip()[:120]}")

if erros:   # arquivo ilegível não pode virar "limpo"
    print("VERDICT=not-executed")
    print("REASON=não consegui ler: " + "; ".join(erros))
    sys.exit(3)
print(f"FILES_ANALYSED={n}")
print(f"SLOP_FINDINGS={len(achados)}")
print(f"DECLARED_EXCEPTIONS={len(excecoes)}")
if excecoes:
    print("--- exceções declaradas (craft-exception): a revisão julga o motivo ---")
    print("\n".join(excecoes))
if achados:
    print("VERDICT=slop-found")
    print("--- arquivo:linha: [regra] o que fazer | trecho ---")
    print("\n".join(achados))
    sys.exit(2)
print("VERDICT=clean-with-exceptions" if excecoes else "VERDICT=clean")
print("NOTE=clean não quer dizer bonito: falta a revisão da tela renderizada (Skill frontend-craft)")
PY
