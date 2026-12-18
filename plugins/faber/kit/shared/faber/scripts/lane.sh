#!/bin/bash
# =============================================================================
# lane.sh — via rápida (lane: fast) da demanda (zero LLM). ARQUITETURA §14.
# Único escritor de `lane` e `lane_size` no state.yaml (H1/H2 negam o resto).
#
# Uso: lane.sh <TASK-XXX> fast <arquivo>... --lines <N>   CTO, antes do G1
#      lane.sh <TASK-XXX> check                           transition.sh, de developed a pr-open
#      lane.sh <TASK-XXX> full --reason "<motivo>"        CTO, a qualquer momento
#
#   fast   aceita (lane: fast, lane_size.planned, G2 not-applicable) ou recusa
#          por tipo, discovery, G1, tamanho previsto, caminho de risco, arquivo
#          novo que não é teste e, em bug, falta de repro vermelho. Nunca grava
#          `approved`.
#   check  mede o diff real (merge-base com <remote>/<trunk> ou <trunk>,
#          --no-renames, sem a pasta da demanda) e grava lane_size.actual;
#          estourou (tamanho, binário, submódulo, symlink, risco, arquivo novo
#          não-teste, bug sem teste, erro de git) → promove. Árvore suja bloqueia
#          sem gravar. Em ready-for-pr, a documentação sob FABER_SPECS_DIR (.md,
#          .mmd, .png) não conta: é a consolidação do doc-writer, e o resto do diff
#          já foi medido até ali.
#   full   promove: lane: full, lane_size.promoted, G1–G5 pending (evidence e
#          note ficam), volta a refinement se estiver entre ready-for-dev e
#          pr-open. Nunca volta a fast.
#
# Exit: 0 ok · 1 recusa/bloqueio, nada gravado · 2 uso/YAML/git · 3 promovida.
# =============================================================================
set -u

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/config.sh
. "$DIR/lib/config.sh"
faber_require_install
TASKS="$DIR/../tasks"
BOARD="$DIR/board.sh"

uso() { echo "uso: lane.sh <TASK-XXX> {fast <arquivo>... --lines <N> | check | full --reason \"...\"}"; exit 2; }
[ $# -ge 2 ] || uso
TASK="$1"; SUB="$2"; shift 2
LINHAS=""; MOTIVO=""; ARQS=""
case "$SUB" in
  fast)
    while [ $# -gt 0 ]; do
      case "$1" in
        --lines) LINHAS="${2-}"; shift; [ $# -gt 0 ] && shift ;;
        *) ARQS="$ARQS$1
"; shift ;;
      esac
    done ;;
  check) [ $# -eq 0 ] || uso ;;
  full) { [ $# -eq 2 ] && [ "$1" = "--reason" ] && [ -n "$2" ]; } || uso; MOTIVO="$2" ;;
  *) uso ;;
esac

STATE="$TASKS/$TASK/state.yaml"
[ -f "$STATE" ] || { echo "ERRO: $STATE não existe"; exit 2; }
N="${TASK##TASK-}"
TOP=$(git -C "$TASKS/$TASK" rev-parse --show-toplevel) || { echo "ERRO: fora de um repositório git"; exit 2; }
PREFIXO=$(git -C "$TASKS/$TASK" rev-parse --show-prefix) || exit 2
SAIDA=$(mktemp) || exit 2
trap 'rm -f "$SAIDA"' EXIT

export FABER_FAST_MAX_FILES FABER_FAST_MAX_LINES FABER_FAST_DENY_PATHS FABER_PROTECTED_PATHS \
  FABER_MIGRATIONS_DIR FABER_SECRET_FILES FABER_SPECS_DIR FABER_REMOTE FABER_TRUNK
# um arquivo por linha; sem glob (set -f), espaço no caminho preservado
set -f; IFS='
'
# shellcheck disable=SC2086
set -- $ARQS
unset IFS; set +f
python3 - "$STATE" "$SUB" "$TOP" "$PREFIXO" "$LINHAS" "$MOTIVO" "$SAIDA" "$TASK" "$@" <<'PY'
import fnmatch, glob, os, re, subprocess, sys, yaml
from datetime import datetime
st, sub, top, prefixo, linhas, motivo, saida, task = sys.argv[1:9]
arqs = [a[2:] if a.startswith("./") else a for a in sys.argv[9:]]
E = lambda k: (os.environ.get(k) or "").strip()
num = lambda k: int(E(k)) if E(k).isdigit() else 0
MAXF, MAXL = num("FABER_FAST_MAX_FILES"), num("FABER_FAST_MAX_LINES")
lista = lambda k: [x.strip().lstrip("/").lower() for x in E(k).split(",") if x.strip()]
mig = E("FABER_MIGRATIONS_DIR").strip("/").lower()
# Lista fixa (nunca removível) + a do projeto. Só por CAMINHO, nunca por
# conteúdo do diff: "password" ou "SELECT" no código não promovem.
RISCO = ([".github/", ".claude/", "faber/", (E("FABER_SPECS_DIR") or "specs").strip("/").lower() + "/global/",
          ".env*", ".gitmodules", "package.json", "package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml",
          "bun.lock", "bun.lockb", "requirements*.txt", "pyproject.toml", "poetry.lock", "uv.lock", "pipfile*",
          "go.mod", "go.sum", "cargo.toml", "cargo.lock", "gemfile*", "composer.json", "composer.lock",
          "pom.xml", "build.gradle*", "*.csproj", "setup.py", "setup.cfg", "pubspec.yaml", "pubspec.lock", "podfile*",
          "package.swift", "package.resolved", "mix.exs", "mix.lock", "deno.json*", "deno.lock", ".npmrc", ".yarnrc*"]
         + ([mig + "/"] if mig else []) + ["migrations/", "migrate/", "alembic/versions/", "schema.prisma"]
         + lista("FABER_SECRET_FILES") + lista("FABER_PROTECTED_PATHS")
         + lista("FABER_FAST_DENY_PATHS"))

def risco(p):  # "x/" = prefixo ou pasta /x/; senão glob no caminho ou no nome
    p = p.lower(); nome = p.rsplit("/", 1)[-1]
    for r in RISCO:
        if (("/" + r) in ("/" + p)) if r.endswith("/") else (fnmatch.fnmatchcase(p, r) or fnmatch.fnmatchcase(nome, r)):
            return r
    return None

# ponytail: teste pelo nome ou pela pasta; chave de globs de teste se um projeto fugir disso
def teste(p):  # a.test.js, a_spec.rb, a_test.go, test_a.py, ATest.java, tests/x.js; ab-test.tsx e spec/Tela.tsx não
    nome = p.rsplit("/", 1)[-1]
    return bool(re.search(r"[._](test|spec)\.[a-z0-9]+$|^test_.*\.py$|_test\.(go|py|rb|exs)$|_spec\.rb$"
                          r"|[a-z0-9]Tests?\.(java|kt|cs|swift|scala)$|^Test[A-Z]\w*\.(java|kt|cs|swift|scala)$", nome)
                or any("/%s/" % x in "/" + p.lower() for x in ("test", "tests", "__tests__")))

def git(*a):
    r = subprocess.run(["git", "-C", top, "-c", "core.quotePath=false"] + list(a), capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError("git %s: %s" % (a[0], (r.stderr.strip().splitlines() or ["?"])[-1]))
    return r.stdout

try:
    d = yaml.safe_load(open(st)); g = d["gates"]
    ls = d.get("lane_size") or {}
    assert isinstance(ls, dict) and all(isinstance(g[k], dict) for k in ("G1", "G2", "G3", "G4", "G5"))
except Exception as exc:
    print(f"ERRO: state.yaml inválido ({exc.__class__.__name__}: {exc})"); sys.exit(2)
pasta = os.path.dirname(st)
agora = datetime.now().astimezone().isoformat(timespec="seconds")

def grava(rc, texto, aviso=None):  # aviso: a mensagem de aceite/promoção, só depois de gravar
    d["updated_at"] = agora
    with open(st + ".tmp", "w", encoding="utf-8") as f:
        yaml.safe_dump(d, f, allow_unicode=True, sort_keys=False)
    os.replace(st + ".tmp", st)
    open(saida, "w").write(f"{d.get('state')}\n{texto}\n")
    if aviso:
        print(aviso)
    sys.exit(rc)

def repro_vermelho():  # log *repro* do evidence.sh com exit ≠ 0
    for p in glob.glob(os.path.join(pasta, "evidence", "*repro*")):
        try:
            cab = open(p, errors="replace").read(4096).splitlines()[:8]
        except OSError:
            continue
        ex = [c.split(":", 1)[1].strip() for c in cab if c.startswith("# exit code:")]
        if cab and "evidence.sh" in cab[0] and ex and ex[0] != "0":
            return True
    return False

if sub == "fast":
    rec = []
    if MAXF <= 0:
        rec.append(f"via rápida desligada (FABER_FAST_MAX_FILES='{E('FABER_FAST_MAX_FILES')}')")
    if d.get("type") not in ("feature", "bug", "tech-debt"):
        rec.append(f"tipo '{d.get('type')}' só no fluxo completo (via rápida: feature, bug, tech-debt)")
    disc = d.get("discovery")
    if (isinstance(disc, dict) and disc.get("required") is True) or os.path.exists(os.path.join(pasta, "requirements")):
        rec.append("demanda de discovery (requirements/) só no fluxo completo")
    if g["G1"].get("status") != "pending":
        rec.append(f"G1 está '{g['G1'].get('status')}': a via rápida se decide antes do G1")
    if ls.get("promoted"):
        rec.append(f"já promovida ao fluxo completo ({ls['promoted']}); não volta à via rápida")
    if not 0 < len(arqs) <= MAXF:
        rec.append(f"{len(arqs)} arquivo(s) previsto(s) (de 1 a {MAXF})")
    if not linhas.isdigit():
        rec.append(f"--lines '{linhas}' inválido (inteiro)")
    elif int(linhas) > MAXL:
        rec.append(f"{linhas} linhas previstas (máx. {MAXL})")
    for a in arqs:
        r = risco(a)
        if r:
            rec.append(f"'{a}' é caminho de risco ({r})")
        elif not teste(a) and subprocess.run(["git", "-C", top, "cat-file", "-e", "HEAD:" + a],
                                             capture_output=True).returncode:
            rec.append(f"'{a}' não existe no HEAD e não é teste (tela, rota ou módulo novo)")
    if d.get("type") == "bug" and not repro_vermelho():
        rec.append(f"bug sem reprodução vermelha: faber/scripts/evidence.sh {task} repro -- <comando que falha>")
    if rec:
        for x in rec:
            print(f"RECUSADA: {x}")
        print("lane: full (nada gravado) — siga o fluxo completo"); sys.exit(1)
    d["lane"] = "fast"
    d["lane_size"] = {"planned": {"files": arqs, "lines": int(linhas)}}
    g["G2"].update(status="not-applicable", approver="cto", at=agora, note="via rápida (lane.sh)")
    grava(0, f"via rápida aceita: {len(arqs)} arquivo(s), ~{linhas} linha(s) ({', '.join(arqs)})",
          f"lane: fast — previsto {len(arqs)} arquivo(s), {linhas} linha(s); G2 not-applicable")

if d.get("lane") != "fast":
    print("lane: full — nada a medir" if sub == "check" else "lane já é full — nada a promover")
    sys.exit(0 if sub == "check" else 1)

if sub == "check":
    motivos, arquivos, n, novos = [], [], 0, []
    fora = ["--", ".", f":(exclude){prefixo}"]
    specs = (E("FABER_SPECS_DIR") or "specs").strip("/")
    medir = fora + ([f":(top,exclude,glob){specs}/**/*.{x}" for x in ("md", "mmd", "png")]
                    if d.get("state") == "ready-for-pr" else [])
    try:
        sujo = git("status", "--porcelain", "--untracked-files=all", *fora).splitlines()
        if sujo:
            print("BLOQUEIO: via rápida: mudança sem commit fora da pasta da demanda — commite antes (nada gravado):")
            for linha in sujo[:5]:
                print(f"  {linha}")
            sys.exit(1)
        bases = [b for b in (f"{E('FABER_REMOTE') or 'origin'}/{E('FABER_TRUNK')}", E("FABER_TRUNK"))
                 if subprocess.run(["git", "-C", top, "rev-parse", "-q", "--verify", b + "^{commit}"],
                                   capture_output=True).returncode == 0]
        if not bases:
            raise RuntimeError(f"trunk '{E('FABER_TRUNK')}' não encontrado")
        mb = git("merge-base", "HEAD", *bases).split()[0]
        for linha in git("diff", "--numstat", "--no-renames", mb, "HEAD", *medir).splitlines():
            a, r, p = linha.split("\t", 2)
            arquivos.append(p)
            if a == "-" or r == "-":
                motivos.append(f"'{p}' é binário")
            else:
                n += int(a) + int(r)
        novos = git("diff", "--name-only", "--no-renames", "--diff-filter=A", mb, "HEAD", *medir).splitlines()
        # submódulo (160000) ou symlink (120000) em qualquer lado: o numstat diz 1 linha, o efeito é outro
        for linha in git("diff", "--raw", "--no-renames", mb, "HEAD", *fora).splitlines():
            meta, p = linha.split("\t", 1); modos = meta.split()[:2]
            if any(m.endswith("160000") for m in modos):
                motivos.append(f"'{p}' é submódulo")
            elif any(m.endswith("120000") for m in modos):
                motivos.append(f"'{p}' é link simbólico")
    except RuntimeError as exc:
        motivos.append(f"erro de git ({exc})")
    if len(arquivos) > MAXF:
        motivos.append(f"{len(arquivos)} arquivos (máx. {MAXF})")
    if n > MAXL:
        motivos.append(f"{n} linhas (máx. {MAXL})")
    motivos += [f"'{p}' é caminho de risco ({risco(p)})" for p in arquivos if risco(p)]
    motivos += [f"'{p}' é arquivo novo que não é teste" for p in novos if not teste(p) and not risco(p)]
    if d.get("type") == "bug" and not any(teste(p) for p in arquivos):
        motivos.append("bug sem teste no diff")
    ls["actual"] = {"files": arquivos, "lines": n, "at": agora}
    d["lane_size"] = ls
    print(f"via rápida: {len(arquivos)} arquivo(s), {n} linha(s) (limite {MAXF}/{MAXL})")
    if not motivos:
        grava(0, f"via rápida medida: {len(arquivos)} arquivo(s), {n} linha(s)")
    motivo = "; ".join(motivos)

# promoção (check estourado ou full): nunca volta a fast
d["lane"] = "full"
ls["promoted"] = motivo
d["lane_size"] = ls
for k in ("G1", "G2", "G3", "G4", "G5"):
    if g[k].get("status") != "pending":
        g[k].update(status="pending", approver=None, at=agora)
grava(3, motivo, f"PROMOVIDA: via rápida → fluxo completo: {motivo} (G1–G5 pending)")
PY
RC=$?
case "$RC" in 0|3) ;; *) exit "$RC" ;; esac
[ -s "$SAIDA" ] || exit 0      # check em lane full: nada gravado
{ read -r ESTADO; IFS= read -r TEXTO; } < "$SAIDA"
[ "$RC" -eq 3 ] && TEXTO="via rápida → fluxo completo: $TEXTO"

git -C "$TOP" add "$STATE" && git -C "$TOP" commit -q -m "chore($TASK): lane $SUB — $TEXTO" \
  || { echo "ERRO: commit falhou"; exit 2; }
if [ "$SUB" = fast ] || [ "$RC" -eq 3 ]; then
  "$BOARD" comment "$N" "🏭 **$TASK**: $TEXTO" || echo "AVISO: comentário não postado"
fi
if [ "$RC" -eq 3 ]; then
  case "$ESTADO" in
    (ready-for-dev|in-development|developed|code-review|validation|my-review|ready-for-pr|pr-open)
      "$DIR/transition.sh" "$TASK" refinement --reason "$TEXTO" \
        || echo "AVISO: volta a refinement falhou — rode: faber/scripts/transition.sh $TASK refinement --reason \"$TEXTO\"" ;;
  esac
fi
exit "$RC"
