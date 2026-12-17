#!/bin/bash
# =============================================================================
# diff-scan.sh — defeitos mecânicos no diff da demanda (zero LLM). ARQUITETURA §18.
# Só aponta: quem decide aviso ou bloqueio é o gate-check (FABER_GUARDS_BLOCK).
#
# Uso: diff-scan.sh <TASK-XXX | pasta-da-demanda>
#        diff de merge-base(<remote>/<trunk>, HEAD) até a árvore do disco
#        (com os não rastreados; nunca faber/tasks/). Uma linha por achado:
#        <slug> <arquivo>:<linha> <detalhe>  — valor de segredo nunca sai.
#        Exit 0 = mediu (com ou sem achado) · 2 = não conseguiu medir.
#      diff-scan.sh --mask     stdin → stdout, valor de segredo vira ***
#      diff-scan.sh --report   por slug, em quantas demandas o AVISO disparou
#                              (faber/tasks/*/log.md) e em quantas persistiu
#                              até -> ready-for-pr (G6)
# Slugs: secret test-skip test-removed lint-suppress debug-log swallowed-error
#        lint-config protected-path guardrail-file
# =============================================================================
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

read -r -d '' PROG <<'PY'
import fnmatch, glob, os, re, sys

SECRET = [  # nome, regex, brando (não dispara em teste, doc ou fixture)
    ("private-key", r"-----BEGIN [A-Z ]*PRIVATE KEY-----", False),
    ("aws-key", r"\bAKIA[0-9A-Z]{16}\b", False),
    ("sk-key", r"\bsk-(?=[A-Za-z0-9_-]*\d)[A-Za-z0-9_-]{20,}", False),
    ("github-token", r"\b(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,})", False),
    ("slack-token", r"\bxox[abprs]-[A-Za-z0-9-]{10,}", False),
    ("stripe-live", r"\b[sr]k_live_[A-Za-z0-9]{16,}", False),
    ("jwt", r"\beyJ[\w-]{10,}\.[\w-]{10,}\.[\w-]{10,}", True),
    ("hardcoded-credential", r"(?i)\b\w*(?:passw(?:or)?d|secret|api_?key|access_?token)\w*(?<!_url)(?<!_uri)(?<!_path)(?<!_name)(?<!_id)(?<!_env)(?<!header)(?<!field)(?<!selector)[\"']?\s*[:=]\s*[\"'](?!AIza|pk_|https?:|arn:|[/#.])(?=[^\"']*\d)(?=[^\"']*[A-Za-z])[^\"'\s${}<>]{10,}[\"']", True),
    ("url-password", r"[a-z][a-z0-9+.-]*://[^/\s:@${}<>]+:(?!//)[^/\s:@${}<>*]{6,}@"
                     r"(?!(?:localhost|127\.0\.0\.1|db|postgres|mysql|redis|mongo)[:/]|example)", True),
]
SECRET = [(n, re.compile(r), b) for n, r, b in SECRET]
# chave=valor: a chave pode ter prefixo/sufixo (AWS_SECRET_ACCESS_KEY, DB_PASS); sem aspas,
# o valor precisa de dígito ou símbolo (token=undefined fica), salvo depois de
# pass/senha/secret, onde só as palavras de COMUM ficam
COMUM = {"undefined", "required", "password", "incorrect", "disabled", "provided", "mismatch", "optional",
         "expected", "invalid", "missing", "changed", "updated", "expired", "redacted", "hidden", "masked"}
CHAVE = re.compile(r"(?i)(\b\w*?(?:passw(?:or)?d|pwd|senha|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authorization)"
                   r"(?:[_-]\w*)?|\b(?:\w*_)?pass(?:[_-]\w*)?)(?<!_url)(?<!_uri)(?<!_path)(?<!_name)(?<!_id)(?<!_file)(?<!_count)"
                   r"([\"']?\s*[:=]\s*)([\"']?)([^\s\"',;]{8,})")
def _chave(m):
    k, sep, q, v = m.groups()
    if q or re.search(r"[^A-Za-z]", v) or (re.search(r"(?i)pass|pwd|senha|secret", k) and v.lower() not in COMUM):
        return k + sep + q + "***"
    return m.group(0)
MASK = [(re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----(?:\s+[A-Za-z0-9+/=]+)*"), "***")] \
    + [(rx, "***") for n, rx, _ in SECRET if n not in ("url-password", "hardcoded-credential")] + [
    (re.compile(r"(?i)(\bbearer\s+)[\w.~+/-]{16,}=*"), r"\1***"),
    (re.compile(r"(?i)(authorization[\"']?\s*[:=]\s*[\"']?basic\s+|\bbasic\s+(?=[A-Za-z0-9+/]*[0-9+/]))[A-Za-z0-9+/]{12,}=*"), r"\1***"),
    (re.compile(r"\b(?:npm_[A-Za-z0-9]{30,}|glpat-[\w-]{20,}|AIza[\w-]{30,})"), "***"),
    (re.compile(r"(?i)(--(?:token|password|passwd|secret|api-key)[ =])\S+"), r"\1***"),
    (re.compile(r"(\bmysql(?:dump|admin)?\b.*?\s-p)\S+"), r"\1***"),
    (CHAVE, _chave),
    (re.compile(r"(//[^/\s:@]*:)[^@\s/]+@"), r"\1***@"),
    (re.compile(r"([?&](?:token|key|secret|sig|signature|password)=)[^&\s]+"), r"\1***"),
]

def mask(s):
    for rx, novo in MASK:
        s = rx.sub(novo, s)
    return s

modo = sys.argv[1]
if modo == "--mask":
    sys.stdout.buffer.write(mask(sys.stdin.buffer.read().decode("utf-8", "surrogateescape"))
                            .encode("utf-8", "surrogateescape"))
    sys.exit(0)

if modo == "--report":
    disparou, persistiu = {}, {}
    for log in sorted(glob.glob(os.path.join(sys.argv[2], "*", "log.md"))):
        viu, fim = set(), set()
        for linha in open(log, encoding="utf-8", errors="replace"):
            for slug in re.findall(r"AVISO\[([a-z-]+)\]", linha):
                viu.add(slug)
                if "-> ready-for-pr " in linha:
                    fim.add(slug)
        for s in viu:
            disparou[s] = disparou.get(s, 0) + 1
        for s in fim:
            persistiu[s] = persistiu.get(s, 0) + 1
    for s in sorted(disparou):
        print(f"{s} disparou={disparou[s]} persistiu={persistiu.get(s, 0)}")
    sys.exit(0)

# ── modo varredura: o diff vem no stdin ─────────────────────────────────────
import yaml
sys.path.insert(0, sys.argv[2])
import faber_config as fc
state_path = sys.argv[3]
E = lambda k: (os.environ.get(k) or "").strip()
L = lambda k: [x.strip() for x in E(k).split(",") if x.strip()]

TEST = re.compile(r"(^|/)(tests?|__tests__|specs?|e2e)/|[._-](test|spec)\.[a-z]+$|(^|/)test_[^/]+\.py$|_test\.(go|py|rb)$|Tests?\.(java|kt|cs)$")
DOC = re.compile(r"\.(md|mdx|txt|rst)$|(^|/)docs?/")
FIXTURE = re.compile(r"\.(example|sample|template)$|(^|/)(fixtures?|__fixtures__|testdata)/")
CLI = re.compile(r"^(packages/[^/]+/)?(scripts?|bin|tools?|cli|cmd|examples?)/|(^|/)(cli|main|manage|__main__)\.[a-z]+$|\.config\.[a-z]+$")
SKIP = re.compile(r"(^|/)(node_modules|vendor|dist|build)/|\.(lock|min\.js|min\.css|map|snap|svg)$|(^|/)(package-lock\.json|pnpm-lock\.yaml|go\.sum)$")
SKIPT = re.compile(r"(?<![.\w])(describe|it|test|context)\.(skip|only|fixme)\b|(?<![.\w])(xit|xdescribe|xtest|fit|fdescribe)\s*\("
                   r"|@(Ignore|Disabled)\b|pytest\.mark\.(skip|xfail)\b|unittest\.skip|pytest\.skip\(|\bt\.Skip(f|Now)?\(|#\[ignore\]")
REF = re.compile(r"TASK-\d+|#\d+|https?://")
SUPPRESS = re.compile(r"eslint-disable|@ts-(ignore|nocheck|expect-error)|#\s*(?:ruff:\s*)?noqa|pyright:\s*ignore|#\s*type:\s*ignore|//\s*nolint|#!?\[allow\(|@SuppressWarnings"
                      r"|(swiftlint|rubocop|pylint):\s*disable|shellcheck\s+disable=|phpcs:ignore|biome-ignore|NOSONAR|istanbul ignore")
PROSA = re.compile(r"(?<![\w/@.-])[a-zà-ú]{3,}(?![\w/(\[-])")
DEBUG = [(re.compile(e), re.compile(r)) for e, r in (
    (r"\.(jsx?|tsx?|mjs|cjs|vue|svelte)$", r"(?<![.\w])console\.(log|debug|trace|dir|table)\s*\(|^\s*debugger\b"),
    (r"\.py$", r"^\s*print\s*\(|\bbreakpoint\(\)|pdb\.set_trace\("),
    (r"\.php$", r"(?<![\w>:])(var_dump|dd|dump|print_r)\s*\("),
    (r"\.rb$", r"binding\.pry|\bbyebug\b"),
    (r"\.go$", r"\bfmt\.Print(ln|f)?\("),
    (r"\.rs$", r"\bdbg!\("),
    (r"\.(java|kt)$", r"System\.out\.print|\.printStackTrace\(\)"))]
DECL = re.compile(r"^\s*(it|test)(\.each\b.*)?\s*\(|^\s*(async\s+)?def\s+test_|^\s*func\s+Test\w*\(|@Test\b|#\[test\]|^\s*it\s+[\"']")
CATCH = re.compile(r"catch\s*(\([^)]*\))?\s*\{\s*\}|\.catch\(\s*(\(\s*\w*\s*\)|\w+)\s*=>\s*\{\s*\}\s*\)|except[^:]*:\s*pass\b")
EXCEPT = re.compile(r"^\s*except\b[^:]*:\s*$")
PASS = re.compile(r"^\s*pass\s*$")
ABRE = re.compile(r"catch\s*(\([^)]*\))?\s*\{\s*$")
FECHA = re.compile(r"^\s*\}")
COMENT = re.compile(r"(?i)^\s*(//|#|/?\*)(?!.*(copyright|licen[sc]|spdx))")
CODIGO = re.compile(r"noqa:\s*[A-Z]+\d+|type:\s*ignore\[")
GUARDA = re.compile(r"^\s*if\b(?!\s*\(?\s*(?:[Tt]rue|1)\b).*(:|\{)\s*$")

# ── parse do diff -M -U0 ────────────────────────────────────────────────────
arquivos, f = [], None
caminho = lambda s: s[1:-1] if s[:1] == '"' == s[-1:] else s  # ponytail: nome com aspas/escape fica com o escape
for linha in sys.stdin.read().split("\n"):
    # sem rename os dois lados são iguais: o \1 acerta nome com ' b/' dentro (src/x b/y.ts)
    m = re.match(r'diff --git "?a/(.*?)"? "?b/\1"?$', linha) or re.match(r'diff --git "?a/(.*?)"? "?b/(.*?)"?$', linha)
    if m:
        f = {"path": caminho(m.group(m.lastindex)), "old": caminho(m.group(1)), "new": False, "hunk": False, "add": [], "rem": []}
        arquivos.append(f); continue
    if f is None:
        continue
    if linha.startswith("@@"):
        m = re.match(r"@@ -(\d+)(?:,\d+)? \+(\d+)", linha)
        na, nn = (int(m.group(1)), int(m.group(2))) if m else (0, 0)
        f["hunk"] = True
    elif not f["hunk"]:  # cabeçalho do arquivo (antes do 1º @@: '--- -- x' dentro do hunk é linha removida)
        if linha.startswith("new file mode"): f["new"] = True
        elif linha.startswith("deleted file mode"): f["path"] = f["old"]
        elif linha.startswith("rename from "): f["old"] = caminho(linha[12:])
        elif linha.startswith("rename to "): f["path"] = caminho(linha[10:])
    elif linha.startswith("+"): f["add"].append((nn, linha[1:])); nn += 1
    elif linha.startswith("-"): f["rem"].append((na, linha[1:])); na += 1

EXCL = L("FABER_REVIEW_DIFF_EXCLUDE")
def pulado(p):
    b = os.path.basename(p)
    return bool(SKIP.search(p)) or any(fnmatch.fnmatch(p, x) or ("/" not in x and fnmatch.fnmatch(b, x)) for x in EXCL)

def unlock():
    try:
        wu = (yaml.safe_load(open(state_path, encoding="utf-8")) or {}).get("workflow_unlock") or {}
    except Exception:
        return False
    return wu.get("authorized") is True and wu.get("by") == E("FABER_OWNER")

achados, saldo = [], {}
diga = lambda slug, p, n, det: achados.append(f"{slug} {p}:{n} {mask(det)}")
PROT, SEGREDOS, MIG = L("FABER_PROTECTED_PATHS"), [s.lower() for s in L("FABER_SECRET_FILES")], E("FABER_MIGRATIONS_DIR").strip("/")
for f in arquivos:
    p = f["path"]
    for q in {p, f["old"]}:  # caminho: vale também a origem de um rename
        b = os.path.basename(q)
        prot = next((x for x in PROT if (("/" + x) in ("/" + q) if x.endswith("/") else (q == x or q.endswith("/" + x)))), None)
        if prot:
            diga("protected-path", q, 1, f"sob FABER_PROTECTED_PATHS ({prot})")
        elif b.lower() in SEGREDOS or re.match(r"\.env\.(?!(.*\.)?(example|sample|template|dist|test|ci)$)", b.lower()):
            diga("protected-path", q, 1, "arquivo de segredo (FABER_SECRET_FILES)")
        elif MIG and q.startswith(MIG + "/") and not f["new"]:
            diga("protected-path", q, 1, "migration que já existia na base")
        elif q.startswith(".github/workflows/") and not unlock():
            diga("protected-path", q, 1, "workflow sem workflow_unlock do owner")
        if q in (".claude/settings.json", "faber/config/faber.env", ".pre-commit-config.yaml") \
                or q.startswith((".claude/hooks/", "faber/scripts/", ".husky/", "lefthook", ".lefthook")):
            diga("guardrail-file", q, 1, "guarda-vidas da fábrica")
    if not f["new"] and (fc.LINT_CFG.match(os.path.basename(f["old"])) or (os.path.basename(p) in ("pyproject.toml", "setup.cfg")
            and any(re.match(r"\s*(extend-)?(ignore|select|disable|per-file-ignores)\s*=", t) for _, t in f["add"] + f["rem"]))):
        diga("lint-config", p, 1, "configuração do lint alterada: corrija o código, não a regra")
    if pulado(p):
        continue
    teste, doc = TEST.search(p), DOC.search(p)
    brando = teste or doc or FIXTURE.search(p)
    if teste:
        d = sum(1 for _, t in f["add"] if DECL.search(t)) - sum(1 for _, t in f["rem"] if DECL.search(t))
        if d:
            saldo[p] = (d, next((n for n, t in f["rem"] if DECL.search(t)), 1))
    anterior = None
    for n, t in f["add"]:
        for nome, rx, so_fora in SECRET:
            if rx.search(t) and not (so_fora and brando):
                diga("secret", p, n, nome)
        guarda = anterior and anterior[0] == n - 1 and GUARDA.match(anterior[1])
        if teste and SKIPT.search(t) and not REF.search(t) and not (guarda and re.search(r"pytest\.skip\(|\bt\.Skip", t)):
            diga("test-skip", p, n, t.strip()[:80])
        m = SUPPRESS.search(t)
        acima = anterior[1] if anterior and anterior[0] == n - 1 and COMENT.match(anterior[1]) else ""
        if m and not doc and not (teste and CODIGO.search(t)) and len(PROSA.findall(t[m.end():] + " " + acima)) < 2:
            diga("lint-suppress", p, n, t.strip()[:80])
        if not (brando or CLI.search(p)):
            for ext, rx in DEBUG:
                if ext.search(p) and rx.search(t):
                    diga("debug-log", p, n, t.strip()[:80])
        if not (teste or doc) and (CATCH.search(t) or (anterior and anterior[0] == n - 1 and ((EXCEPT.match(anterior[1]) and PASS.match(t)) or (ABRE.search(anterior[1]) and FECHA.match(t))))):
            diga("swallowed-error", p, n, t.strip()[:80])
        anterior = (n, t)
total = sum(d for d, _ in saldo.values())
if total < 0:
    for p, (d, n) in saldo.items():
        if d < 0:
            diga("test-removed", p, n, f"{d} declaração(ões) de teste (saldo de todos os testes: {total})")
if achados:
    print("\n".join(achados))
PY

case "${1:-}" in
  (--mask) exec python3 -c "$PROG" --mask ;;
  (--report) exec python3 -c "$PROG" --report "$DIR/../tasks" ;;
  (""|-*) echo "uso: diff-scan.sh <TASK-XXX|pasta> | --mask | --report"; exit 2 ;;
esac

# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install
if [ -d "$1" ]; then PASTA="$1"
elif [ -d "$DIR/../tasks/$1" ]; then PASTA="$DIR/../tasks/$1"
else echo "diff-scan: pasta da demanda não encontrada ($1)"; exit 2; fi
TOP=$(git -C "$PASTA" rev-parse --show-toplevel 2>/dev/null) || { echo "diff-scan: $PASTA fora de um repositório git"; exit 2; }
cd "$TOP" || exit 2
BASE=$(faber_base "$TOP") || { echo "diff-scan: sem base (merge-base de HEAD com $FABER_REMOTE/$FABER_TRUNK ou $FABER_TRUNK)"; exit 2; }
TREE=$(faber_tree "$TOP") || { echo "diff-scan: não consegui ler a árvore do disco"; exit 2; }
export FABER_PROTECTED_PATHS FABER_SECRET_FILES FABER_MIGRATIONS_DIR FABER_REVIEW_DIFF_EXCLUDE FABER_OWNER
SAIDA=$(git -c core.quotepath=off diff -M -U0 --no-color --no-ext-diff --no-textconv "$BASE" "$TREE" \
          -- . ':(exclude)faber/tasks' ':(exclude).claude/worktrees') \
  || { echo "diff-scan: git diff falhou"; exit 2; }
printf '%s\n' "$SAIDA" | python3 -c "$PROG" scan "$DIR/../../.claude/hooks" "$PASTA/state.yaml" \
  || { echo "diff-scan: a varredura falhou"; exit 2; }
