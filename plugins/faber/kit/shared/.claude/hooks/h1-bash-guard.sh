#!/bin/bash
# H1 — guarda-vidas de Bash (PreToolUse). ARQUITETURA §13-H1 e §19.
# Regras FIXAS (núcleo da fábrica):
#   deny  push/merge/commit do git envolvendo o trunk ou a branch de produção
#         (ref explícito, --all/--mirror/refspec com *, ou a branch atual do
#         diretório onde o git roda, seguindo cd, -C, checkout/switch e
#         worktree add) · gh pr merge · gh api com escrita em endpoints
#         protegidos (merge de PR, refs do trunk/produção, workflows) ·
#         mutations GraphQL de merge.
#         state.yaml pelo shell: comando que o cita só passa se for leitor
#         (cat, grep, sed/yq sem -i...), git ou script de faber/scripts/;
#         redirecionar para ele, nunca. Na linha que o cita (inclusive por
#         variável, laço ou glob), argumento com $, glob ou {} e comando que
#         recebe de xargs também não. find com raiz em faber/, ., .. ou pasta do
#         projeto e filtro que pode casar o state.yaml (sem -name, ou -name que
#         casa) não entrega a quem grava (-exec sed -i/cp/mv/rm..., -delete, | xargs
#         sed -i); leitor (grep, cat) e cópia para fora (cp {} /tmp/bk/) seguem livres. Aspas $'...' valem decodificadas
#         (\xHH, \NNN, \uHHHH). Vale em qualquer modo. Também git checkout/
#         restore/reset <ref> de arquivo (e checkout-index, read-tree -u) que traz de volta o state.yaml (ou a pasta da
#         demanda/faber/tasks; com ref ou --source, qualquer pasta que a contenha,
#         exclusão :!x, caminho com $ e --pathspec-from-file).
#   aviso pular os hooks do git (--no-verify, commit -n, core.hooksPath, HUSKY=0,
#         SKIP=, LEFTHOOK=0, GIT_CONFIG_*), gravar core.hooksPath com git config e
#         chmod -x/rm/mv em .husky/ ou .git/hooks/; deny com no-verify em
#         FABER_GUARDS_BLOCK.
#         Evidência só cresce, em qualquer modo: rm, mv, truncate, shred, sed -i, git rm,
#         find -delete e gravar por cima (>, >>, tee, cp) de arquivo que já existe em
#         faber/tasks/*/evidence/ ou faber/bootstrap/evidence/. Criar arquivo novo é livre.
#         Registro de ativação do modo autônomo (.git/faber-autonomy.json): só o
#         autonomy.sh grava.
#   Modo autônomo ligado (contrato ativo, §24), em qualquer permission_mode:
#   deny  ssh/scp/sftp/rsync e docker remoto (--context, -H, DOCKER_HOST) para máquina que
#         não é o ssh_alias do contrato, e as opções que trocam o destino (-F, -J, -l,
#         -o HostName=...); sem dedicated, comando remoto destrutivo fora do workdir;
#         escrita no contrato e no ~/.ssh.
#   passa gate-set G1 approved --by contract --delivery X (quem confere o contrato é o
#         script). Em bypass, workflow-unlock vira deny: ninguém para confirmar.
#   ask   autonomy.sh start, sempre: confirmar o diálogo É o "pode ir" do Owner.
#   ask   git reset --hard e git clean -f (apagam trabalho não commitado e
#         evidências); em bypass, deny.
#   ask   escrita via shell (sed -i, tee, mv, cp, rm, >) em paths protegidos do
#         H2 · gate-set com G1/G6/G8 'approved' e workflow-unlock (a confirmação
#         do diálogo É a decisão do Owner).
# Regras CONFIGURÁVEIS (faber/config/faber.env):
#   deny  qualquer comando contendo um token de FABER_REFS_DENY (ex.: ref
#         de PROD) · regex de FABER_CMDS_DENY.
#   ask   comando contendo token de FABER_REFS_CONFIRM (ex.: ref de HML) ·
#         regex de FABER_CMDS_CONFIRM (ex.: db push, docker push).
# Modo bypass (sessão em bypassPermissions + FABER_BYPASS=on): ninguém está na
#   tela, então nada aqui pode travar a sessão num diálogo. Os deny seguem
#   iguais; FABER_REFS_CONFIRM/FABER_CMDS_CONFIRM passam livres; escrita via
#   shell em path protegido vira deny. Só o gate-set de G1/G6/G8 e o
#   workflow-unlock continuam ask — decisões humanas, onde a sessão deve parar.
# Como julga: primeiro o argv de cada comando simples. git/gh valem em qualquer
#   posição (strace, flock, find -exec não escondem); $(...), crases, eval, shell
#   com heredoc/here-string e todo argumento com espaço que não é mensagem
#   (bash -c, su -c, watch '...', C='...') são lidos de novo como comando. Depois
#   o PISO: as regras da v2.0.0 (mais reset --hard/clean -f) sobre o texto bruto,
#   menos o que com certeza não é comando (mensagem -m/--title/--body/--reason de
#   git/gh/scripts, corpo de heredoc que vira arquivo ou mensagem, leitor no topo
#   da linha, comando que o argv já julgou como git/gh) — o H1 nunca fica mais
#   brando que a v2.0.0. Comando que não dá para separar (aspas abertas) ou shell
#   lendo comandos de um pipe/xargs cai inteiro no texto bruto, com as regras
#   novas de push (--all, --mirror, +ref, :ref, *) sobre as palavras dele.
#   checkout/switch só valem para o comando seguinte quando o elo é &&; diretório
#   que não se resolve (cd "$X", -C "$(pwd)") usa também a branch da sessão.
# Limite: o H1 evita acidente e atalho, não é sandbox. Comando montado em tempo de
#   execução (base64, printf em pedaços, script gravado e rodado depois, alias ou
#   função) passa; quem protege main/develop de verdade é a proteção de branch.
# Protocolo: JSON no stdin; decisão via hookSpecificOutput no stdout; exit 0
# sem output = sem opinião (segue o fluxo normal de permissões).
TMP=$(mktemp) || exit 0
trap 'rm -f "$TMP"' EXIT
cat > "$TMP"
python3 - "$TMP" "$(cd "$(dirname "$0")" && pwd)" <<'PYEOF'
import fnmatch, functools, json, os, re, shlex, subprocess, sys

sys.path.insert(0, sys.argv[2])
try:
    import faber_config as fc
except Exception:
    fc = None

try:
    with open(sys.argv[1]) as f:
        data = json.load(f)
except Exception:
    sys.exit(0)

if data.get("tool_name") != "Bash":
    sys.exit(0)

cmd = (data.get("tool_input") or {}).get("command") or ""
cwd = data.get("cwd") or os.getcwd()
cfg = fc.carregar(cwd) if fc else {}
BYPASS = fc.em_bypass(data, cfg) if fc else False
OWNER_NOME = cfg.get("FABER_OWNER_NAME", "Owner")
TRUNK = cfg.get("FABER_TRUNK", "develop")
MAIN = cfg.get("FABER_MAIN", "main")
PROTEGIDAS = set(fc.branches_protegidas(cfg)) if fc else {TRUNK, MAIN, "main", "master"}
PROT_RE = "|".join(re.escape(b) for b in sorted(PROTEGIDAS, key=len, reverse=True))


def decide(decision, reason):
    if decision == "deny":
        reason += " Não contorne por outro caminho: registre como pendência e siga."
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }
    }))
    sys.exit(0)


# aspas $'...' do bash: \xHH, \NNN, \uHHHH... só se resolvem na execução
ANSI = re.compile(r"\$'((?:\\.|[^'\\])*)'", re.S)
ESC = {"a": "\a", "b": "\b", "e": "\x1b", "E": "\x1b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v"}


def desc(s):
    """Conteúdo de $'...' como o bash o entrega."""
    def um(m):
        e = m.group(1)
        if e[0] in "xuU" and len(e) > 1:
            return chr(min(int(e[1:], 16), 0x10FFFF))
        if e[0] in "01234567":
            return chr(int(e, 8))
        if e[0] == "c":
            return chr(ord(e[1]) & 31)
        return ESC.get(e, e if e in "\\'\"?" else "\\" + e)
    return re.sub(r"\\(x[0-9a-fA-F]{1,2}|u[0-9a-fA-F]{1,4}|U[0-9a-fA-F]{1,8}|[0-7]{1,3}|c.|.)", um, s, flags=re.S)


def ansi(t):
    """Para as regras de texto: t, t com cada $'...' decodificado e o conteúdo de cada $'...'
    (contado a partir de todo $', para que aspas que enganam a contagem não escondam nada)."""
    if "$'" not in t:
        return t
    frag = [desc(m.group(1)) for m in re.finditer("(?=" + ANSI.pattern + ")", t, re.S)]
    return "\n".join([t, ANSI.sub(lambda m: desc(m.group(1)), t)] + frag)


def separa(seg):
    """shlex.split com o $'...' fora de aspas decodificado, como o bash faz."""
    out, i, q = [], 0, None
    while i < len(seg):
        c = seg[i]
        if q != "'" and c == "\\":
            out.append(seg[i:i + 2]); i += 2
            continue
        m = ANSI.match(seg, i) if not q else None
        if m:
            out.append(shlex.quote(desc(m.group(1)))); i = m.end()
            continue
        if c == "'" and q != '"' or c == '"' and q != "'":
            q = None if q else c
        out.append(c); i += 1
    return shlex.split("".join(out))


@functools.lru_cache(maxsize=None)
def branch_atual(d):
    try:
        r = subprocess.run(["git", "symbolic-ref", "--short", "HEAD"],
                           cwd=d, capture_output=True, text=True, timeout=5)
        return r.stdout.strip() if r.returncode == 0 else ""
    except Exception:
        return ""


# 1. Tokens proibidos (ex.: ref de PROD) — deny absoluto (§13-H1/§19)
for tok in (fc.lista(cfg, "FABER_REFS_DENY") if fc else []):
    if tok and tok in ansi(cmd):
        decide("deny",
               f"H1: comando contém um token PROIBIDO ('{tok}', FABER_REFS_DENY — "
               "ex.: ambiente de produção). Nenhum agente age ali: mudanças chegam por CI "
               f"ou manualmente por {OWNER_NOME} (§13-H1/§19).")

# Detecção de refs protegidas como alvo (evita casar feature/main-menu, origin/main)
ref_protegida = re.compile(r"(?<![\w/.-])(" + PROT_RE + r")(?![\w-])")
refs_heads = re.compile(r"refs/heads/(" + PROT_RE + r")(?![\w-])")
ENDPOINT_PROTEGIDO = re.compile(
    r"pulls/[^\s'\"]+/merge\b"
    r"|/merges\b"
    r"|git/refs/heads/(" + PROT_RE + r")(?![\w-])"
    r"|actions/workflows")
MERGE_GRAPHQL = re.compile(r"mergePullRequest|enablePullRequestAutoMerge|mergeBranch\b")


def nega_push_ref(ref):
    decide("deny",
           f"H1: push envolvendo '{ref}' é proibido — {TRUNK}/{MAIN} só "
           f"recebem código via PR mergeada por {OWNER_NOME} no GitHub (§13-H1/§19).")


trocas = {}     # diretório -> branch escolhida por checkout/switch/worktree antes no comando
incertas = set()    # diretórios cuja troca veio antes de ; || | ou quebra de linha (pode ter falhado)
anterior = {}   # diretório -> branch antes da última troca (checkout -)


def branches(d):
    """Branches possíveis onde o git roda: a registrada antes no comando (só ela, se o elo
    foi &&) e a real; diretório que não existe ($X, ~+, cd que falha) usa a da sessão."""
    k = os.path.normpath(d)
    reg = [trocas[k]] if k in trocas else []
    if reg and k not in incertas:
        return reg
    if os.path.isdir(d):
        return reg + [branch_atual(d)]
    return reg + (branches(cwd) if k != os.path.normpath(cwd) else [])


def nega_branch_atual(acao, d):
    for b in branches(d):
        if b in PROTEGIDAS:
            decide("deny",
                   f"H1: {acao} com a branch atual '{b}' (protegida) é proibido — trabalhe em "
                   f"feature branch; {TRUNK}/{MAIN} só mudam via PR (§13-H1/§19).")


def nega_pr_merge():
    decide("deny",
           f"H1: merge de PR é exclusivo de {OWNER_NOME}, manualmente no GitHub "
           "(gate G8) — nunca via gh pr merge (§19). Com contrato de autonomia que o autorize, "
           "o caminho é faber/scripts/merge-pr.sh TASK-XXX, só para o trunk (§24).")


def nega_api(texto, escrita):
    if escrita and ENDPOINT_PROTEGIDO.search(texto):
        decide("deny",
               "H1: gh api com método de escrita em endpoint protegido (merge de PR, "
               f"refs de {TRUNK}/{MAIN} ou workflows) é proibido — equivale a burlar "
               "G8/H1 (§19).")
    if re.search(r"\bgraphql\b", texto) and MERGE_GRAPHQL.search(texto):
        decide("deny",
               "H1: mutation GraphQL de merge (mergePullRequest/mergeBranch/"
               f"enablePullRequestAutoMerge) é proibida — merge é exclusivo de {OWNER_NOME} "
               "no GitHub (G8/§19).")


@functools.lru_cache(maxsize=None)
def ambiente():
    """Ambiente do contrato de autonomia ativo, ou None com o modo desligado."""
    rec = fc.autonomia(cwd) if fc else None
    return rec["contract"]["environment"] if rec else None


def nega_state():
    decide("deny",
           "H1: escrita no state.yaml pelo shell é negada em qualquer modo — gates, "
           "estado e histórico só mudam pelos scripts: faber/scripts/gate-set.sh, "
           "transition.sh e workflow-unlock.sh (ui_impact, discovery, pr e related_to "
           "pelo Edit). Para ler, cat/grep/yq passam (§13-H1).")


# Leitura do comando por argumentos: separa em comandos simples (; && || | &,
# quebra de linha, parênteses, chaves), pula comentário e corpo de heredoc e trata
# como comando também o conteúdo de $(...), crases, eval, heredoc/here-string
# entregue a um shell e todo argumento com espaço que não é mensagem (bash -c '...',
# su -c '...', watch '...', C='git push ...').
SHELLS = {"bash", "sh", "zsh", "dash", "ksh"}
# prefixo -> opções que levam valor separado (sudo -u x, nice -n 5, timeout -s KILL)
PREFIXOS = {"sudo": {"-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-U"},
            "env": {"-u", "-C", "-S"}, "nice": {"-n"}, "ionice": {"-c", "-n", "-p"},
            "timeout": {"-k", "-s"}, "gtimeout": {"-k", "-s"}, "stdbuf": {"-i", "-o", "-e"},
            "caffeinate": {"-t", "-w"}, "watch": {"-n", "-d"},
            "xargs": {"-I", "-n", "-P", "-L", "-d", "-E", "-s", "-a"}}
PREFIXOS.update(dict.fromkeys(("command", "builtin", "time", "nohup", "exec", "chronic",
                               "!", "{", "if", "then", "elif", "else", "while", "until", "do"), set()))
# leitores: não executam nem gravam nada; os argumentos deles são dados, não comando
LEITORES = {"cat", "head", "tail", "less", "more", "grep", "egrep", "fgrep", "rg", "wc", "cut", "sort",
            "uniq", "diff", "cmp", "stat", "ls", "file", "test", "[", "[[", "echo", "printf", "nl", "tac", "jq",
            "md5", "md5sum", "shasum", "sha256sum", "basename", "dirname", "realpath", "readlink",
            "true", "false", ":"}
# palavras do shell que só citam, mudam de diretório ou criam diretório (cd $W; mkdir -p "$E")
PALAVRAS = {"for", "select", "case", "done", "fi", "esac", "}", "cd", "pushd", "popd", "mkdir"}
MENSAGEM = {"-m", "--message", "--title", "-t", "--body", "-b", "--notes", "--note", "--subject", "--reason"}
# glob sob faber/tasks pode ser o state.yaml; em evidence/ e handoffs/ (sem ..) não
CITA_STATE = re.compile(r"state\.yaml|faber/tasks/(?![\w.-]+/(?:evidence|handoffs)[/*?](?!\S*\.\.))\S*[*?[{]", re.I)
ATRIBUI = {"export", "declare", "local", "readonly", "typeset"}
SOLTO = re.compile(r"[$`*?[]|\{\}")     # argumento que só se resolve na execução
# só substituições do sed (s/a/b/g;...), sem os comandos e/w, que executam e gravam
TROCA_SED = re.compile(r"(?:[\d,$]*s([^\w\s\\;])(?:\\.|(?!\1)[^\\\n])*\1(?:\\.|(?!\1)[^\\\n])*\1[gpI\d]*(?:;\s*|$))+")


def troca_sed(av, seg, a):
    """O argumento é texto de troca do sed entre aspas simples: o shell não o expande."""
    return (bool(av) and os.path.basename(av[0]) == "sed" and "'" + a + "'" in seg
            and bool(TROCA_SED.fullmatch(a)))


def arg_shell(av):
    """Índice do primeiro argumento do shell que não é opção (bash -x -o pipefail x.sh)."""
    k = 1
    while k < len(av) and av[k][:1] in ("-", "+") and av[k] not in ("-", "--"):
        k += 2 if av[k] in ("-o", "+o", "-O", "+O") else 1
    return k


vivos = []      # corpos de heredoc com $(...) ou crase que o shell executa: ficam no piso


def substituicoes(corpo, prof):
    """Comandos de $(...) e crases num corpo de heredoc sem aspas, no formato de varrer()."""
    out, i = [], 0
    while i < len(corpo):
        crase = corpo[i] == "`"
        if crase or corpo.startswith("$(", i):
            sub, i = varrer(corpo, i + (1 if crase else 2), "`" if crase else ")", prof + 1)
            out += [x[:4] + (True,) + x[5:] for x in sub]
        i += 2 if corpo[i] == "\\" else 1
    if out:
        vivos.append(corpo)
    return out


def varrer(s, i=0, ate=None, prof=0):
    """[(texto, alvos de redirecionamento, linhas de heredoc, recebe pipe, dentro de
    $(...), veio depois de &&)] de s[i:] até o fechamento `ate` (')' ou '`'); devolve
    também o índice do fechamento. ValueError se aspas ou parênteses ficarem abertos."""
    if prof > 8:
        raise ValueError("aninhamento demais")
    segs, cur, alvos, docs = [], [], [], []
    ent, tubo, elo = [], False, False
    q, fundo, n = None, 0, len(s)

    def fecha(proximo_tubo=False):
        nonlocal ent, tubo, elo
        t = "".join(cur).strip()
        if t:
            segs.append((t, list(alvos), ent, tubo, False, elo))
            ent, tubo, elo = [], proximo_tubo, False
        else:
            tubo = tubo or proximo_tubo
        del cur[:], alvos[:]

    while i < n:
        c = s[i]
        if q == "'":
            q = None if c == "'" else q
            cur.append(c); i += 1
            continue
        if c == "\\":
            cur.append(s[i:i + 2]); i += 2
            continue
        if c == "'" and not q:
            if cur and cur[-1] == "$":      # $'...': \' não fecha a aspa
                m = re.match(r"'(?:\\.|[^'\\])*'", s[i:], re.S)
                if not m:
                    raise ValueError("aspas abertas")
                cur.append(m.group(0)); i += m.end()
                continue
            q = "'"
            cur.append(c); i += 1
            continue
        if c == "`" and ate == "`":
            fecha()
            return segs, i
        if c == "`" or s.startswith("$(", i) or (not q and s[i:i + 2] in ("<(", ">(")):
            crase = c == "`"
            sub, j = varrer(s, i + (1 if crase else 2), "`" if crase else ")", prof + 1)
            segs += [x[:4] + (True,) + x[5:] for x in sub]
            cur.append(s[i:j + 1]); i = j + 1
            continue
        if c == '"':
            q = None if q else '"'
        if q or c == '"':
            cur.append(c); i += 1
            continue
        # fora de aspas
        if c == "#" and "".join(cur)[-1:] in ("", " ", "\t"):
            while i < n and s[i] != "\n":
                i += 1
            continue
        if s.startswith("<<<", i):      # here-string não é heredoc: não engole as linhas seguintes
            cur.append("<<<"); i += 3
            continue
        m = re.match(r"<<-?\s*((?:'[^']*'|\"[^\"]*\"|\\.|[^\s;&|<>()'\"\\])+)", s[i:]) \
            if s.startswith("<<", i) else None
        if m:   # <<'E'OF termina em EOF; com aspas ou barra, o corpo é literal
            fim = re.sub(r"['\"\\]", "", m.group(1))
            docs.append((fim, ent, fim != m.group(1)))
            cur.append(m.group(0)); i += m.end()
            continue
        if c == ">" or s.startswith("&>", i):
            op = re.match(r"&?>{1,2}[|&]?\s*", s[i:]).group(0)
            alvo = re.match(r"[^\s;&|<>()]*", s[i + len(op):]).group(0)
            if alvo != "/dev/null" and not (op.rstrip().endswith("&") and re.fullmatch(r"\d*-?", alvo)):
                alvos.append(re.sub(r"['\"\\]", "", ANSI.sub(lambda m: desc(m.group(1)), alvo)))     # > 'state'.yaml = > state.yaml
            cur.append(op); i += len(op)
            continue
        if c == "\n":
            fecha()
            i += 1
            for d, corpo, literal in docs:
                ini = len(corpo)
                while i < n:
                    k = s.find("\n", i)
                    k = n if k < 0 else k
                    linha, i = s[i:k], k + 1
                    if linha.strip() == d:
                        break
                    corpo.append(linha)
                if not literal:     # sem aspas, o shell executa $(...) e crase do corpo
                    segs += substituicoes("\n".join(corpo[ini:]), prof)
            del docs[:]
            continue
        if c == ")" and fundo == 0 and ate == ")":
            fecha()
            return segs, i
        if s.startswith("&&", i):   # só depois de && o comando anterior com certeza deu certo
            fecha(); elo = True; i += 2
            continue
        if c == "|":    # `|` liga o próximo comando à saída deste; `||` não
            duplo = s.startswith("||", i)
            fecha(not duplo); i += 2 if duplo else 1
            continue
        if c in "();&":
            fundo = fundo + 1 if c == "(" else max(fundo - (c == ")"), 0)
            fecha(); i += 1
            continue
        cur.append(c); i += 1
    if q or ate:
        raise ValueError("aspas ou parênteses abertos")
    fecha()
    return segs, n


def mensagens(toks):
    """Valores de mensagem (-m, --title, --body...) de git, gh ou script da fábrica: texto, não comando."""
    k = next((k for k, t in enumerate(toks)
              if os.path.basename(t) in ("git", "gh") or "faber/scripts/" in t), len(toks))
    pos = [a for a in toks[k + 1:] if not a.startswith("-")]
    base = os.path.basename(toks[k]) if k < len(toks) else ""
    # texto posicional: título do new-task.sh <tipo> "<título>", mensagem do board.sh comment <n> "<msg>"
    out = pos[1:2] if base == "new-task.sh" else pos[2:] if base == "board.sh" and pos[:1] == ["comment"] else []
    for j in range(k + 1, len(toks)):
        a = toks[j]
        if (a in MENSAGEM or re.fullmatch(r"-[a-zA-Z]+m", a)) and j + 1 < len(toks):
            out.append(toks[j + 1])
        elif a.startswith("--") and a.split("=", 1)[0] in MENSAGEM and "=" in a:
            out.append(a.split("=", 1)[1])
    return out


def comandos(texto, prof=0):
    """[(argv sem prefixos, alvos, texto, tokens, heredoc, no topo, via xargs, depois de &&)]
    de cada comando simples, inclusive os aninhados."""
    out = []
    for seg, alvos, ent, tubo, dentro, elo in varrer(texto, prof=prof)[0]:
        av = toks = separa(seg)
        xargs = False
        while av and (os.path.basename(av[0]) in PREFIXOS or re.match(r"[A-Za-z_]\w*=", av[0])):
            pre, av = os.path.basename(av[0]), av[1:]
            xargs = xargs or pre == "xargs"
            while pre in PREFIXOS and av and av[0].startswith("-") and av[0] != "-":
                av = av[2:] if av[0] in PREFIXOS[pre] else av[1:]
            if pre in ("timeout", "gtimeout") and av:
                av = av[1:]     # a duração
        if av and av[0] in ATRIBUI and all(re.match(r"-|[A-Za-z_]\w*(=|$)", a) for a in av[1:]):
            av = []     # export X=... é atribuição pura
        nome = os.path.basename(av[0]) if av else ""
        out.append((av, alvos, seg, toks, ent, prof == 0 and not dentro, xargs, elo))
        if dentro and ent and prof:     # bash -c "$(cat <<EOF ... EOF)": o corpo vira comando
            out += comandos("\n".join(ent), prof + 1)
        if nome in LEITORES:
            continue
        if xargs and nome in SHELLS | {"eval"}:
            raise ValueError("xargs entregando comandos a um shell")   # texto bruto
        if nome == "eval":
            out += comandos(" ".join(av[1:]), prof + 1)
            continue
        if nome in SHELLS:      # heredoc ou here-string (bash <<< '...'); -c cai na regra abaixo
            corpo = "\n".join(ent + [a[3:] or (av[j + 1] if j + 1 < len(av) else "")
                                     for j, a in enumerate(av) if a.startswith("<<<")])
            if corpo.strip():
                out += comandos(corpo, prof + 1)
            elif tubo and (curta(av[1:], "s") or not [a for a in av[1:] if not a.startswith("-")]):
                raise ValueError("shell lendo comandos do pipe")   # texto bruto
        msgs = mensagens(toks)
        for t in toks:      # argumento com espaço pode ser comando (su -c, watch, C='...')
            if re.search(r"\s", t) and t not in msgs and not troca_sed(av, seg, t):
                try:
                    out += comandos(re.sub(r"^(\S*?=)?!?", "", t, count=1), prof + 1)
                except ValueError:
                    pass    # não é comando que se separe: fica para o piso (texto bruto)
    return out


def sem_redir(av):
    """argv sem redirecionamentos (2>&1, >/dev/null, 2> x, < x): não são argumentos."""
    out, pula = [], False
    for a in av:
        m = None if pula else re.search(r"\d*&?[<>]", a)
        if m and re.search(r"\s", a[:m.start()]):
            m = None        # espaço antes do >: argumento entre aspas (ssh x "echo a > b")
        if not pula and (not m or m.start()):
            out.append(a[:m.start()] if m else a)
        pula = not pula and bool(re.fullmatch(r"\d*(<<?-?|<>|&?>{1,2}[|&]?)", a))
    return out


def existe_branch(nome, d):
    """Há branch local ou remota com esse nome (senão, checkout X é de arquivo, tag ou commit)."""
    try:
        return bool(subprocess.run(["git", "-C", d, "for-each-ref", "--count=1", "refs/heads/" + nome,
                                    "refs/remotes/*/" + nome],
                                   capture_output=True, text=True, timeout=5).stdout.strip())
    except Exception:
        return False


def git_sub(av, d):
    """(subcomando, argumentos, diretório, -c k=v) do git, pulando as opções
    globais; -C muda o diretório e -c alias.X=... é resolvido."""
    i, confs = 1, []
    while i < len(av) and av[i].startswith("-"):
        if av[i] in ("-C", "-c", "--config-env") and i + 1 < len(av):
            if av[i] == "-C":
                d = os.path.join(d, os.path.expanduser(av[i + 1]))
            else:
                confs.append(av[i + 1])
        elif av[i].startswith(("-c", "--config-env=")):     # -ck=v, --config-env=k=VAR
            confs.append(av[i].split("=", 1)[1] if av[i][1] == "-" else av[i][2:])
        i += 2 if av[i] in ("-C", "-c", "--git-dir", "--work-tree", "--namespace", "--config-env") else 1
    if i >= len(av):
        return "", [], d, confs
    sub, args = av[i], av[i + 1:]
    for c in confs:
        k, _, v = c.partition("=")
        if k.lower() == "alias." + sub.lower() and v.split():
            sub, args = v.split()[0], v.split()[1:] + args
    return sub, args, d, confs


def gh_pos(av):
    """Os dois primeiros argumentos posicionais do gh (ex.: pr merge, api ...)."""
    out, i = [], 1
    while i < len(av) and len(out) < 2:
        a = av[i]
        i += 2 if a in ("-R", "--repo") else 1
        if not a.startswith("-"):
            out.append(a)
    return out


def longa(a, *nomes):
    """Opção longa, inclusive abreviada como o git aceita (--mirr, --ha)."""
    op = a.split("=", 1)[0]
    return len(op) >= 4 and any(n.startswith(op) for n in nomes)


def curta(args, letra):
    """Opção curta, sozinha ou agrupada (-fdx, -pi)."""
    return any(re.fullmatch(r"-[a-zA-Z]*" + letra + r".*", a) for a in args)


def fabrica(av):
    """Script da fábrica, direto ou via bash/sh/python (bash -x faber/scripts/x.sh)."""
    if not av:
        return False
    k = arg_shell(av) if re.fullmatch(r"(ba|z|da|k)?sh|python[\d.]*", os.path.basename(av[0])) else 0
    return k < len(av) and "faber/scripts/" in av[k]


def leitor(av):
    """Comando que só lê: pode citar o state.yaml."""
    nome = os.path.basename(av[0]) if av else ""
    if nome == "sort":
        return not (curta(av[1:], "o") or any(longa(a, "--output") for a in av))
    if nome == "uniq":      # uniq entrada saída grava a saída
        return len([a for a in av[1:] if not a.startswith("-")]) < 2
    if nome in ("sed", "yq"):
        return not (curta(av[1:], "i") or any(longa(a, "--in-place", "--inplace") for a in av))
    if nome in ("awk", "gawk"):
        return not any("inplace" in a for a in av)
    if nome == "find":
        return not any(a == "-delete" or a.startswith("-fprint") or a == "-fls" for a in av) and all(
            leitor(av[k + 1:]) for k, a in enumerate(av) if a in ("-exec", "-execdir", "-ok", "-okdir"))
    return nome in LEITORES


GRAVA = {"cp", "mv", "rm", "tee", "truncate", "dd", "ln", "install", "rsync", "sponge", "patch", "ed", "ex",
         "vi", "vim", "nvim", "shred", "unlink", "eval"} | SHELLS


def so_origem(nome, args, ph):
    """cp/ln/install/rsync que recebe o arquivo achado (ph: {} do find -exec ou do xargs -I) só como
    origem: destino no -t, ou ph seguido só de argumentos que não são opção. Na dúvida, grava."""
    if nome not in ("cp", "ln", "install", "rsync") or not ph or not any(ph in a for a in args):
        return False
    if nome == "rsync" and any(longa(a, "--remove-source-files", "--remove-sent-files") for a in args):
        return False    # apaga a origem, como o mv
    for j, a in enumerate(args):
        if nome != "rsync" and (a in ("-t", "--target-directory") or a.startswith("--target-directory=")):
            return ph not in (a.split("=", 1)[1] if "=" in a else args[j + 1] if j + 1 < len(args) else ph)
    resto = args[max(j for j, a in enumerate(args) if ph in a) + 1:]
    return bool(resto) and not any(a.startswith("-") for a in resto)


def marca(toks):
    """Marca do xargs -I/-i/--replace (o arquivo vai onde ela está); sem ela, None (vai para o fim)."""
    k = next((k for k, t in enumerate(toks) if os.path.basename(t) == "xargs"), len(toks))
    j = k + 1
    while j < len(toks) and toks[j].startswith("-"):
        a = toks[j]
        if a == "-I":
            return toks[j + 1] if j + 1 < len(toks) else None
        if a.startswith("-I") or a.startswith("--replace=") or a.startswith("-i"):
            return a.split("=", 1)[1] if "=" in a else a[2:] or "{}"
        if a == "--replace":
            return "{}"
        j += 2 if a in PREFIXOS["xargs"] else 1
    return None


def escreve(av, ph=None):
    """Executor que grava o arquivo que recebe (find -exec, xargs): sed/yq/perl -i, cp, mv, rm, shell...
    em qualquer posição (flock f sed -i); leitor (grep, cat) e cópia que só o lê (cp {} /tmp/bk/) não."""
    if not av or leitor(av):
        return False
    return any(os.path.basename(a) in GRAVA and not so_origem(os.path.basename(a), av[k + 1:], ph)
               or os.path.basename(a) in ("perl", "ruby") and curta(av[k + 1:], "i")
               or os.path.basename(a) in ("sed", "yq", "awk", "gawk", "sort", "uniq") and not leitor(av[k:])
               for k, a in enumerate(av))


def find_estado(av, d):
    """find que pode listar o state.yaml: raiz em faber/, ., .., ~, pasta com faber/tasks ou que só se
    resolve na execução, e filtro -name/-iname/-type (fora ! e -not) ausente ou que casa o arquivo."""
    if not av or os.path.basename(av[0]) != "find":
        return False
    k = 1
    while k < len(av) and re.fullmatch(r"-[HLPEXdsx]+", av[k]):
        k += 1
    raizes = []
    while k < len(av) and av[k][:1] != "-" and av[k] not in ("(", "!", ")", ","):
        raizes.append(av[k]); k += 1

    def raiz(r):
        p = os.path.normpath(os.path.join(d, os.path.expanduser(r))).replace(os.sep, "/")
        return bool(re.search(r"[$`]|^~", r) or re.fullmatch(r"\.\.?(/\.\.)*", os.path.normpath(r))
                    or re.search(r"(^|/)(faber|\.claude)(/|$)", p) or os.path.isdir(os.path.join(p, "faber", "tasks")))
    if not any(raiz(r) for r in raizes or ["."]):
        return False
    nomes, fora, tipos, neg, ou = [], [], [], False, False
    for j in range(k, len(av) - 1):
        a = av[j]
        if a in ("-exec", "-execdir", "-ok", "-okdir"):
            break       # filtro depois do -exec não restringe o que ele recebe
        if a in ("!", "-not"):
            neg = True
            continue
        ou = ou or a in ("-o", "-or")
        if a in ("-name", "-iname"):
            (fora if neg else nomes).append(av[j + 1].lower() if a == "-iname" or not neg else av[j + 1])
        if not neg and a == "-type":
            tipos.append(av[j + 1])
        neg = False
    # ! -name state.yaml (sem -o) tira o arquivo; padrão com $ só se resolve na execução
    return (not tipos or any("f" in t for t in tipos)) and (not nomes or any(
        re.search(r"[$`]", n) or fnmatch.fnmatchcase("state.yaml", n) for n in nomes)) and (ou or not any(
            not re.search(r"[$`]", n) and fnmatch.fnmatchcase("state.yaml", n) for n in fora))


def find_grava(av, d):
    """find que pode listar o state.yaml e o apaga (-delete) ou o entrega a quem grava (-exec sed -i...)."""
    if not find_estado(av, d):
        return False
    execs = [k for k, a in enumerate(av) if a in ("-exec", "-execdir", "-ok", "-okdir")]
    return "-delete" in av or any(escreve(av[k + 1:next((j for j in range(k + 1, len(av)) if av[j] in (";", "+")),
                                                      len(av))], "{}") for k in execs)


# pasta dos hooks do git: chmod -x, rm ou mv ali desliga os hooks como o --no-verify
GANCHOS = re.compile(r"(^|/)(\.husky|\.git/hooks)(/|$)")


def tira_x(av):
    """chmod que tira a execução (-x, a-x, u=rw, 644)."""
    modos = [a for a in av[1:] if re.fullmatch(r"[ugoa]*[-+=][rwxXstugo]*(,[ugoa]*[-+=][rwxXstugo]*)*|[0-7]{3,4}", a)]
    return any(re.search(r"-[rwXstugo]*x|=[^,x]*(,|$)", m) or m.isdigit() and not int(m[-3]) & 1 for m in modos)


def grava_hookspath(args):
    """git config [--global|--local|--worktree|--file f] [set] core.hooksPath <valor>; --get, --unset, --list não."""
    pos, j = [], 0
    while j < len(args):
        a = args[j]
        j += 1
        if a in ("-f", "--file", "--blob", "--type", "--default", "--comment"):
            j += 1
        elif re.match(r"--(get|unset|list|remove-section|rename-section|edit)|-[le]$", a):
            return False
        elif a[:1] != "-":
            pos.append(a)
    pos = pos[1:] if pos[:1] == ["set"] else pos
    return len(pos) > 1 and pos[0].lower() == "core.hookspath"


def cita(av, toks, alvos, ent, rx=CITA_STATE):
    """O comando cita o state.yaml (ou o padrão rx): argumento, alvo de redirecionamento ou
    heredoc de interpretador; fora mensagem e fora o corpo que um shell/eval executa (julgado à parte)."""
    nome = os.path.basename(av[0]) if av else ""
    fora = set(mensagens(toks))
    if nome == "eval":
        fora.update(av[1:])
    elif nome in SHELLS:
        fora.update(a for a in av[1:] if re.search(r"\s", a))
    texto = [t for t in toks if t not in fora] + alvos
    texto += ent if re.fullmatch(r"python[\d.]*|node|ruby|perl", nome) else []
    return any(rx.search(t) for t in texto)


def checa_push(args):
    """Push que envia várias branches (--all, --mirror, :, *, matching) ou ref protegida."""
    for a in args:
        if longa(a, "--all", "--mirror") or a in (":", "+:", "push.default=matching") \
                or (not a.startswith("-") and "*" in a):
            decide("deny",
                   f"H1: push com '{a}' envia várias branches, inclusive {TRUNK}/{MAIN} — "
                   f"elas só recebem código via PR mergeada por {OWNER_NOME} no GitHub "
                   "(§13-H1/§19). Envie só a feature branch.")
        alvo = ref_protegida.search(a) or refs_heads.search(a)
        if alvo:
            nega_push_ref(alvo.group(1))


PULA_ENV = re.compile(r"(HUSKY=0|HUSKY_SKIP_HOOKS=.+|LEFTHOOK=0|SKIP=.+|GIT_CONFIG_(COUNT|PARAMETERS|KEY_\d+|VALUE_\d+)=.*)$")
LONGAS_VALOR = {"--message", "--file", "--reuse-message", "--reedit-message", "--author", "--date", "--template",
                "--fixup", "--squash", "--pathspec-from-file", "--cleanup", "--trailer"}


def pula_hooks(sub, args, confs, env):
    """Como o git pula os hooks (--no-verify, -n do commit, core.hooksPath, HUSKY=0...), ou None.
    O texto de -m e das opções com valor nunca conta; a leitura para em --."""
    if sub not in ("commit", "push", "merge", "cherry-pick", "rebase", "am", "revert", "pull"):
        return None
    for e in env:
        if PULA_ENV.match(e):
            return e.split("=")[0] + "="
    if any(c.split("=", 1)[0].lower() == "core.hookspath" for c in confs):
        return "core.hooksPath"
    j = 0
    while j < len(args):
        t = args[j]
        j += 1
        if t == "--":
            break
        if t.startswith("--"):
            nome = t.split("=", 1)[0]
            if len(nome) >= 6 and "--no-verify".startswith(nome):
                return "--no-verify"
            j += nome in LONGAS_VALOR and "=" not in t
        elif t[:1] == "-" and sub == "commit":
            for k, ch in enumerate(t[1:]):
                if ch == "n":
                    return "-n"
                if ch in "uS":      # valor opcional, colado
                    break
                if ch in "mFCct":   # consome o resto do grupo ou o token seguinte
                    j += k == len(t) - 2
                    break
    return None


def chaves(p):
    """{a,b} do shell: um caminho por alternativa. Intervalo ({a..c}) ou chaves demais ficam como curinga."""
    m = re.search(r"\{([^{}]*,[^{}]*)\}", p) if p.count("{") < 5 else None
    return [y for x in m.group(1).split(",") for y in chaves(p[:m.start()] + x + p[m.end():])] if m else [p]


def julga_git(av, d, solto, env=()):
    """Regras por argumento de um `git ...` em qualquer posição do comando simples;
    env = atribuições antes do git e exportadas antes na linha."""
    global DESTRUTIVO, AVISO
    sub, args, gdir, confs = git_sub(sem_redir(av), d)
    motivo = pula_hooks(sub, args, confs, env) or (sub == "config" and grava_hookspath(args) and "core.hooksPath")
    if motivo:
        msg = (f"H1: git {sub} com {motivo} pula os hooks do git (lint, testes, mensagem): "
               "rode com os hooks e corrija o que eles apontarem.")
        if fc and fc.bloqueia(cfg, "no-verify"):
            decide("deny", msg)
        AVISO = AVISO or ("no-verify", msg)
    # checkout/restore de arquivo: trazer o state.yaml de volta restaura gates e estado antigos.
    # Vale o arquivo, a pasta da demanda e faber/tasks; com ref ou --source, também a pasta que
    # os contém (. na raiz, faber) e o glob a partir dela. Trocar de branch não cita caminho.
    if sub == "checkout-index" or sub == "read-tree" and curta(args, "u"):
        nega_state()        # encanamento que grava arquivos do índice ou de um ref por cima dos atuais
    if sub in ("checkout", "restore", "reset"):
        corte = args.index("--") if "--" in args else len(args)
        pos = [a for k, a in enumerate(args[:corte]) if a[:1] != "-"
               and not (k and args[k - 1] in ("-b", "-B", "--orphan", "-s", "--source"))]
        if sub == "restore":
            fonte = curta(args, "s") or any(longa(a, "--source") for a in args)
            specs = pos + args[corte + 1:]
        else:   # checkout <ref> -- x, checkout <ref> x: o primeiro é a fonte
            fonte = bool(pos) if corte < len(args) else len(pos) > 1
            specs = args[corte + 1:] if corte < len(args) else pos[1:] if fonte else pos
            if sub == "reset" and (not fonte or pos[0] in ("HEAD", "@")):
                specs = []      # só tira do índice
        if any(longa(a, "--pathspec-from-file") for a in args) or fonte and "xargs" in map(os.path.basename, env):
            nega_state()    # caminhos lidos de arquivo ou da entrada: não dá para julgar
        for p in [y for x in specs for y in chaves(x)]:
            # mágica do pathspec: :/x, :(top)x e :(glob,icase)x; exclusão (:!x, :^x, :(exclude)x)
            # sem outro caminho vale a raiz toda; $(pwd)/x e ~+/x só se resolvem na execução
            m = re.match(r":\(([^)]*)\)|:([/!^]*):?", p)
            mag = m.group(1).lower() if m and m.group(1) is not None else (m.group(2) if m else "")
            if fonte and (re.search(r"[!^]|exclude", mag) or re.search(r"[$`]|^~[+-]", p)):
                nega_state()
            p = os.path.join((fc.git_root(gdir) if fc else None) or gdir, p[m.end():]) \
                if m and re.search(r"/|top", mag) else p[m.end():] if m else p
            alvo = os.path.normpath(os.path.join(gdir, os.path.expanduser(p))).replace(os.sep, "/")
            glob = re.search(r"[*?[{]", alvo)     # {a..c} do shell também pode montar o caminho
            pasta = os.path.dirname(alvo[:glob.start()]) if glob else alvo
            if "faber/tasks/" in alvo.lower() and CITA_STATE.search(alvo) \
                    or re.search(r"(^|/)faber/tasks(/[^/]+)?$", alvo, re.I) \
                    or fonte and (os.path.isdir(os.path.join(pasta, "faber", "tasks"))
                                  or os.path.basename(pasta).lower() == "faber"
                                  and os.path.isdir(os.path.join(os.path.dirname(pasta), "faber", "tasks"))):
                nega_state()
    chave = os.path.normpath(gdir)
    # checkout/switch muda a branch daquele diretório para os comandos seguintes
    if sub in ("checkout", "switch"):
        novo = [args[k + 1] for k, a in enumerate(args[:-1]) if a in ("-b", "-B", "-c", "-C", "--orphan")]
        pos = [a for a in args[:args.index("--") if "--" in args else len(args)] if a == "-" or a[:1] != "-"]
        arquivo = sub == "checkout" and ("--" in args or len(pos) > 1)    # checkout develop src/a.js
        destino = novo[0] if novo else (pos[0] if pos and not arquivo else "")
        if not novo and any(a == "-t" or a.startswith("--track") for a in args):
            destino = destino.split("/", 1)[-1]     # -t origin/main = main
        if destino in ("-", "@{-1}"):     # volta à branch anterior (ponytail: sem troca antes, fica a atual)
            destino = anterior.get(chave, "")
        # nome que não é branch (arquivo, glob, tag, erro de digitação) não troca: vale a branch de antes
        if novo or destino and (destino in PROTEGIDAS or destino == anterior.get(chave)
                                or existe_branch(destino, gdir)):
            anterior[chave] = trocas.get(chave) or branch_atual(gdir)
            trocas[chave] = destino
            incertas.discard(chave)
    # git worktree add <dir> [<branch>]: a branch daquele diretório
    if sub == "worktree" and args[:1] == ["add"]:
        w = args[1:]
        novo = [w[k + 1] for k, a in enumerate(w[:-1]) if a in ("-b", "-B")]
        pos = [a for k, a in enumerate(w) if not a.startswith("-") and not (k and w[k - 1] in ("-b", "-B", "--reason"))]
        if pos:
            trocas[os.path.normpath(os.path.join(gdir, pos[0]))] = \
                novo[0] if novo else (pos[1] if len(pos) > 1 else os.path.basename(pos[0]))
    # config que muda o que o push envia (-c ou git config: remote.X.push, push.default,
    # alias com push): o valor vale como argumento de push; alias é usado depois, então
    # valem também as palavras do texto todo
    if sub == "config":
        kv = [a for a in args if not a.startswith("-")]
        confs = confs + ([kv[0] + "=" + " ".join(kv[1:])] if len(kv) > 1 else [])
    conf_push = []
    for c in confs:
        k, _, v = c.partition("=")
        k = k.lower()
        if k == "push.default":
            conf_push.append(k + "=" + v.strip().lower())
        elif re.fullmatch(r"remote\..+\.push", k) or (k.startswith("alias.") and "push" in v):
            conf_push += v.split()
            solto = solto or k.startswith("alias.")
    # 2. push envolvendo trunk/produção: ref explícito, várias branches ou branch atual.
    #    Argumento que só se resolve na execução ($B, xargs, {}): valem as palavras do texto todo.
    if sub == "push" or conf_push:
        checa_push((args if sub == "push" else []) + conf_push + (PALAVRAS_CMD if solto else []))
    if sub == "push":
        nega_branch_atual("push", gdir)
    # 3. merge / commit com a branch atual protegida (§19)
    if sub in ("commit", "merge"):
        nega_branch_atual(sub, gdir)
    if (sub == "reset" and any(longa(a, "--hard") for a in args)) or (
            sub == "clean" and (curta(args, "f") or any(longa(a, "--force") for a in args))
            and not (curta(args, "n") or any(longa(a, "--dry-run") for a in args))):
        DESTRUTIVO = "git " + sub
    return bool(sub)


def nega_evidencia(p):
    decide("deny",
           f"H1: '{p}' é evidência já gravada — não se apaga, move nem sobrescreve, mesmo a que "
           "falhou (em qualquer modo). Rode de novo pelo faber/scripts/evidence.sh: ele cria o próximo "
           "número, e vale o log mais recente.")


# apagar a pasta da demanda (ou a de todas) apaga a evidência junto
PASTA_EVID = re.compile(r"(^|/)faber(/tasks(/(TASK-|[*?])[^/]*)?|/bootstrap)?/?$", re.I)
APAGA = {"rm", "mv", "shred", "unlink", "truncate", "rmdir"}


def checa_evidencia(av, alvos, d, xargs):
    """Nega apagar, mover ou gravar por cima de evidência. ponytail: git restore/checkout de
    evidência commitada e apagar o worktree inteiro passam; o commit dela já está no git."""
    def junta(a):
        return os.path.normpath(os.path.join(d, os.path.expanduser(a))).replace(os.sep, "/")

    def existe(a):
        p = junta(a)
        return bool(fc.EVIDENCIA.search(p)) and (os.path.isfile(p) or bool(re.search(r"[*?$`]", p)))
    for a in alvos:
        if existe(a):
            nega_evidencia(a)
    if not av or leitor(av):
        return
    for k, t in enumerate(av):
        nome, args = os.path.basename(t), av[k + 1:]
        pos = [y for a in args if a[:1] != "-" for y in chaves(a)]
        some, grava = [], []
        if nome in APAGA:
            if nome == "rm" and "--cached" in args:     # git rm --cached: só sai do índice
                continue
            corte = nome == "mv" and len(pos) > 1 and not any(a in ("-t", "--target-directory") for a in args)
            some, grava = (pos[:-1], pos[-1:]) if corte else (pos, [])
            if xargs and linha_evid:
                nega_evidencia("evidence/")
        elif nome in ("sed", "yq", "perl", "ruby") and not leitor(av[k:]) and curta(args, "i"):
            some = [a for a in pos if fc.EVIDENCIA.search(junta(a))]
        elif nome == "tee":
            grava = pos
        elif nome in ("cp", "install", "ln", "rsync"):
            grava = pos[-1:]
        elif nome == "dd":
            grava = [a[3:] for a in pos if a.startswith("of=")]
        elif nome == "find" and k == 0 and ("-delete" in av or any(
                a in ("-exec", "-execdir", "-ok", "-okdir") and escreve(av[j + 1:], "{}") for j, a in enumerate(av))):
            some = [a for a in pos if "/" in a or a == "."]
        for a in some:
            p = junta(a)
            if fc.EVIDENCIA.search(p) or PASTA_EVID.search(p) and nome != "find" and (
                    os.path.isdir(os.path.join(p, "tasks")) or not re.search(r"(^|/)faber/?$", p, re.I)):
                nega_evidencia(a)
        for a in grava:
            p = junta(a)
            nomes = [os.path.join(a, os.path.basename(o)) for o in pos[:-1]] if os.path.isdir(p) else [a]
            for x in nomes:
                if existe(x):
                    nega_evidencia(x)


# ── modo autônomo: só a máquina do contrato (§24) ──────────────────────────
REMOTO = re.compile(r"(?:/\S*bin/)?(ssh|scp|sftp|rsync|mosh|autossh|ssh-copy-id|docker|docker-compose)$")
SSH_VALOR = {"ssh": "BbcDEeFIiJLlmOoPpQRSWw", "scp": "cDFiJloPSX", "sftp": "BbcDFiJloPRSsX"}
# opção que leva a outra máquina, a outra configuração ou a outro usuário
SSH_DESVIA = {"ssh": "FJWlDRw", "scp": "FJDS", "sftp": "FJDS"}
SSH_O = re.compile(r"(BatchMode|Connect\w+|ServerAlive\w+|StrictHostKeyChecking|LogLevel|Control\w+|RequestTTY|"
                   r"PasswordAuthentication|Compression|IdentitiesOnly|TCPKeepAlive)\s*[= ]", re.I)
GERENCIA = {"sudo", "doas", "su", "dd", "shutdown", "reboot", "poweroff", "halt", "systemctl", "service", "kill",
            "killall", "pkill", "crontab", "useradd", "userdel", "usermod", "passwd", "fdisk", "parted", "mount",
            "umount", "apt", "apt-get", "yum", "dnf", "apk", "snap"}


def nega_remoto(porque):
    amb = ambiente()
    alvo = f"'{amb.get('ssh_alias')}'" if amb.get("ssh_alias") else "esta máquina, sem nenhuma remota"
    decide("deny", f"H1 (modo autônomo): {porque}. O contrato só autoriza {alvo}; outra máquina "
                   f"exige um novo \"pode ir\" de {OWNER_NOME} (§24).")


def compartilhada(texto):
    """Máquina compartilhada (sem dedicated): comando remoto destrutivo só na pasta do projeto."""
    raiz = ambiente()["workdir"]
    fora = f"'{ambiente()['ssh_alias']}' é compartilhada: apagar, mover ou gravar só dentro de {raiz}, com caminho absoluto ou depois de cd"

    def dentro(a, d):
        p = os.path.normpath(os.path.join(d or "/~", a))
        return not re.search(r"[$`~]", p) and (p == raiz or p.startswith(raiz + "/"))
    try:
        lidos = comandos(texto)
    except ValueError:
        nega_remoto("não consegui separar o comando remoto numa máquina compartilhada; escreva um mais simples")
    d = None
    for av, alvos, _, toks, _, _, xargs, _ in lidos:
        if any(os.path.basename(t) in GERENCIA or os.path.basename(t).startswith("mkfs") for t in toks[:len(toks) - len(av) + 1]):
            nega_remoto(f"'{' '.join(toks[:3])}' mexe na máquina inteira, e ela é compartilhada")
        if av[:1] == ["cd"] and len(av) > 1:
            d = os.path.normpath(os.path.join(d or "/~", av[1]))
        if any(not dentro(a, d) and not a.startswith("/tmp/") for a in alvos):
            nega_remoto(fora)
        for k, t in enumerate(av):
            nome, args = os.path.basename(t), av[k + 1:]
            if nome in APAGA | {"chmod", "chown", "cp", "ln", "tee"} or nome == "find" and not leitor(av[k:]) \
                    or nome == "sed" and curta(args, "i") or nome == "rsync" and any(a.startswith("--del") for a in args):
                pos = [a for a in args if a[:1] != "-"]
                pos = pos[1:] if nome in ("chmod", "chown", "sed") else pos[:1] if nome == "find" else pos
                if xargs or not pos or any(not dentro(a, d) for a in pos):
                    nega_remoto(fora)
            if nome in ("docker", "docker-compose"):
                docker_compartilhado(nome, args, dentro(".", d))


def docker_compartilhado(nome, args, na_pasta):
    pos = [a for a in args if a[:1] != "-"]
    compose = nome == "docker-compose" or pos[:1] == ["compose"]
    if "prune" in pos or not compose and set(pos[:2]) & {"rm", "rmi", "stop", "kill", "restart", "remove", "down"} \
            or compose and not na_pasta and set(pos) & {"rm", "stop", "kill", "down", "restart"}:
        nega_remoto("a máquina é compartilhada: pare e apague contêiner só com docker compose na pasta do projeto")


def julga_remoto(nome, args, ent, xargs):
    """ssh/scp/sftp/rsync/docker em qualquer posição do comando: o destino é o do contrato."""
    amb = ambiente()
    if amb is None:
        return
    alias = amb.get("ssh_alias")
    if nome in ("docker", "docker-compose"):
        j = 0
        while j < len(args) and args[j][:1] == "-":
            a, _, v = args[j].partition("=")
            curto = re.fullmatch(r"-([Hc])(.+)", args[j])
            if curto and a[:2] != "--":
                a, v = "-" + curto.group(1), curto.group(2)
            com_valor = a in ("-H", "--host", "-c", "--context", "--config", "-l", "--log-level", "-f", "--file",
                              "-p", "--project-name", "--project-directory", "--profile", "--env-file")
            if com_valor and not v:
                j += 1
                v = args[j] if j < len(args) else ""
            if a in ("-H", "--host", "-c", "--context", "--config"):
                checa_docker(v)
                if v != "default" and not v.startswith("unix://") and not amb.get("dedicated"):
                    docker_compartilhado(nome, args[j + 1:], True)
            j += 1
        if args[j:j + 1] == ["context"] and args[j + 1:j + 2] and args[j + 1] in ("use", "create", "update", "import"):
            if args[j + 1] != "use":
                nega_remoto(f"docker context {args[j + 1]} muda para onde o docker aponta")
            checa_docker(args[-1])
        return
    if nome in ("mosh", "autossh", "ssh-copy-id"):
        nega_remoto(f"use ssh em vez de {nome}")
    pos, j = [], 0
    while j < len(args):
        a = args[j]
        j += 1
        if nome == "rsync":
            if a[:1] != "-":
                pos.append(a)
            elif re.fullmatch(r"-[a-zA-Z]*[efBMT]|--(rsh|exclude|include|filter|exclude-from|include-from|files-from|rsync-path)", a):
                j += 1
            continue
        if a[:1] != "-" or a == "-":
            pos.append(a)
            if nome == "ssh":
                break       # o resto é o comando remoto
            continue
        for k, ch in enumerate(a[1:], 1):
            if ch not in SSH_VALOR[nome]:
                continue
            v = a[k + 1:]
            if not v:
                v, j = args[j] if j < len(args) else "", j + 1
            meio = v.split(":")
            if ch in SSH_DESVIA[nome] or ch == "o" and not SSH_O.match(v) or ch == "L" and nome == "ssh" and (
                    len(meio) < 3 or meio[-2] not in ("localhost", "127.0.0.1")):
                nega_remoto(f"a opção -{ch} do {nome} pode levar a outra máquina ou a outro usuário")
            break
    if nome == "ssh":
        if pos and pos[0] != alias or not pos and xargs:
            nega_remoto(f"ssh para '{pos[0] if pos else '?'}'")
        if pos and not amb.get("dedicated"):
            compartilhada(" ".join(args[j:]) + "\n" + "\n".join(ent))
        return
    if xargs:
        nega_remoto(f"{nome} com destino vindo de xargs")
    for i, a in enumerate(pos):
        m = re.match(r"([^/:]+):(.*)$", a, re.S)
        if nome == "sftp" and i == 0 and not m:
            m = re.match(r"(.*)()$", a, re.S)
        if re.match(r"\S*[$`]", a) and not m:
            nega_remoto(f"{nome} com destino que só se resolve na execução ('{a}')")
        if not m:
            continue
        if m.group(1) != alias or m.group(2)[:1] == ":":
            nega_remoto(f"{nome} para '{a}'")
        p = os.path.normpath(m.group(2) or "~")
        if nome != "sftp" and i == len(pos) - 1 and not amb.get("dedicated") and p != amb["workdir"] \
                and not p.startswith(amb["workdir"] + "/"):
            nega_remoto(f"a máquina é compartilhada: copie só para dentro de {amb['workdir']}")


def checa_docker(v):
    alias = ambiente().get("ssh_alias")
    if v != "default" and not v.startswith("unix://") and not (alias and v in (alias, "ssh://" + alias)):
        nega_remoto(f"docker apontando para '{v}'")


def julga_gh(av):
    """Regras por argumento de um `gh ...` em qualquer posição do comando simples."""
    av = sem_redir(av)
    pos = gh_pos(av)
    # 4. gh pr merge — merge é sempre humano, no GitHub (G8)
    if pos == ["pr", "merge"]:
        nega_pr_merge()
    # 5. gh api — escrita nos endpoints que driblariam G8/H1
    if pos[:1] == ["api"]:
        metodo, campos = "", False
        for k, a in enumerate(av):
            if a in ("-X", "--method") and k + 1 < len(av):
                metodo = av[k + 1]
            elif a.startswith("--method="):
                metodo = a.split("=", 1)[1]
            elif a.startswith("-X"):
                metodo = a[2:].lstrip("=")
            elif re.fullmatch(r"-[fF].*|--(field|raw-field|input)(=.*)?", a):
                campos = True
        nega_api(" ".join(av), campos or metodo.upper() in ("PUT", "POST", "PATCH", "DELETE"))
    return bool(pos) and pos[0] != "alias"


def piso(t):
    """Regras sobre o texto bruto (as da v2.0.0). Valem sempre, depois das por argumento:
    o H1 nunca fica mais brando que antes."""
    global DESTRUTIVO, GATE, UNLOCK, INICIO
    if re.search(r"\bgit\b[^\n]*\bpush\b", t):
        alvo = ref_protegida.search(t) or refs_heads.search(t)
        if alvo:
            nega_push_ref(alvo.group(1))
        nega_branch_atual("push", cwd)
    if re.search(r"\bgit\b[^\n]*\b(merge|commit)\b", t):
        nega_branch_atual("commit/merge", cwd)
    if re.search(r"\bgh\b[^\n]*\bpr\b[^\n]*\bmerge\b", t):
        nega_pr_merge()
    if re.search(r"\bgh\s+api\b", t):
        nega_api(t, re.search(r"(?:-X|--method)[=\s]*['\"]?(PUT|POST|PATCH|DELETE)\b", t, re.I)
                 or re.search(r"(?:^|\s)(--input\b|-f\b|-F\b|--field\b|--raw-field\b)", t))
    if re.search(r"\bgit\b[^\n]*\b(reset\b[^\n]*--hard|clean\b[^\n]*\s-[a-zA-Z]*f)", t):
        DESTRUTIVO = DESTRUTIVO or "git reset/clean"
    GATE = GATE or bool(re.search(r"\bgate-set(\.sh)?\b", t) and re.search(r"\bG(1|6|8)\b", t)
                        and re.search(r"\bapproved\b", t))
    INICIO = INICIO or bool(re.search(r"\bautonomy(\.sh|\.py)?['\"]?\s+(\S+\s+)?['\"]?start\b", t))
    UNLOCK = UNLOCK or bool(re.search(r"\bworkflow-unlock(\.sh)?\b", t) and not re.search(r"--revoke\b", t))


DESTRUTIVO = None   # git reset --hard / git clean -f achado (ask; em bypass, deny)
INICIO = False  # autonomy.sh start: o "pode ir" do Owner
GATE = UNLOCK = False   # gate-set G1/G6/G8 approved / workflow-unlock achados pelo texto bruto
CMD = cmd.replace("\\\n", "")
# palavras do texto todo, sem aspas e separando ${B:-main}: para push com argumento solto
PALAVRAS_CMD = re.split(r"[\s;&|()<>`{}]+|:[-=+?]", re.sub(r"[\"'\\]", "", ansi(CMD)))
try:
    CMDS = comandos(CMD)
except ValueError:
    CMDS = None      # aspas abertas, shell lendo do pipe: regras sobre o texto bruto (falha fechada)

def corta(texto, pedacos):
    """Tira do texto uma ocorrência literal de cada pedaço; o que não acha, fica (mais rígido)."""
    for c in pedacos:
        texto = texto.replace(c, " ", 1) if c else texto
    return texto


def g1_contrato(av):
    """gate-set.sh TASK-N G1 approved --by contract ... com todos os argumentos por extenso."""
    if not fabrica(av):
        return False
    k = next(k for k, a in enumerate(av) if "faber/scripts/" in a)
    a = av[k + 1:]
    return (os.path.basename(av[k]) == "gate-set.sh" and a[1:3] == ["G1", "approved"] and a.count("--by") == 1
            and a[a.index("--by") + 1:][:1] == ["contract"] and not any(re.search(r"[$`]|\{\}", x) for x in a))


# quem cita ssh/docker como nome de pacote ou de arquivo, sem executar
INSTALA = {"brew", "apt", "apt-get", "yum", "dnf", "apk", "npm", "pip", "pip3", "man", "which", "type", "git", "gh",
           "mkdir", "rm", "cp", "mv", "pgrep", "pkill", "killall"}
linha_evid = False
AVISO = None    # (slug, mensagem) de uma regra que só avisa: sai no fim, se nada negar antes
if CMDS is not None:
    linha_cita = any(cita(av, toks, alvos, ent) for av, alvos, _, toks, ent, *_ in CMDS)
    linha_find = any(find_estado(av, cwd) for av, *_ in CMDS)   # find ... | xargs sed -i
    linha_evid = bool(fc) and any(re.search(r"\bevidence\b", t) for _, _, _, toks, *_ in CMDS for t in toks)
    exportados = []     # export HUSKY=0; git commit ...
    dir_atual = cwd     # ponytail: cd é seguido em ordem, sem escopo de subshell
    # arquivos que a linha executa (bash x.sh, ./x.sh, . x.sh): heredoc gravado neles é comando
    executados = set()
    for av, *_ in CMDS:
        k = arg_shell(av) if av and os.path.basename(av[0]) in SHELLS else 1 if av[:1] in (["."], ["source"]) else 0
        executados.update(os.path.basename(a) for a in av[k:k + 1])
    # piso: texto bruto menos o que com certeza não é comando — leitor no topo da linha
    # sem $(...)/crase, comando que o argv já julgou como git/gh, valor de mensagem com
    # espaço (uma vez, na forma entre aspas) e corpo de heredoc que vira mensagem (git,
    # gh, scripts) ou arquivo que a linha não executa (cat > x.md <<EOF)
    cortes, mensagem, todas, corpos = [], set(), set(), []
    for av, alvos, seg, toks, ent, topo, xargs, elo in CMDS:
        nome = os.path.basename(av[0]) if av else ""
        if topo and not elo:    # depois de ; || | ou quebra de linha a troca anterior pode ter falhado
            incertas.update(trocas)
        # state.yaml: só leitor, git e script da fábrica citam; redirecionar para ele, nunca.
        # Na linha que cita o state.yaml, argumento que só se resolve na execução também não.
        # Sob faber/tasks (cd ou sessão), glob e {} também citam o state.yaml.
        livre = not av or nome in PALAVRAS or leitor(av) or nome == "git" or fabrica(av)
        sob_tasks = "faber/tasks" in dir_atual.replace(os.sep, "/")
        if any(CITA_STATE.search(a) or (linha_cita and SOLTO.search(a)) for a in alvos) or not livre and (
                cita(av, toks, alvos, ent) or (linha_cita or sob_tasks) and (
                    xargs or any(SOLTO.search(a) and not troca_sed(av, seg, a) for a in av[1:]))) \
                or find_grava(av, dir_atual) or linha_find and nome != "find" and escreve(av, xargs and marca(toks)) and (
                    xargs or any(SOLTO.search(a) and not troca_sed(av, seg, a) for a in av[1:])):
            nega_state()
        if nome in ("chmod", "rm", "mv") and (nome != "chmod" or tira_x(av)) and any(GANCHOS.search(a) for a in av[1:]):
            msg = (f"H1: {nome} em .husky/ ou .git/hooks/ desliga os hooks do git (lint, testes, mensagem): "
                   "rode com os hooks e corrija o que eles apontarem.")
            if fc and fc.bloqueia(cfg, "no-verify"):
                decide("deny", msg)
            AVISO = AVISO or ("no-verify", msg)
        if fc:
            checa_evidencia(av, alvos, dir_atual, xargs)
            registro = re.compile(re.escape(fc.AUTONOMIA))
            if any(registro.search(a) for a in alvos) or not leitor(av) and cita(av, toks, alvos, ent, registro):
                decide("deny", "H1: a ativação do modo autônomo só muda por faber/scripts/autonomy.sh (§24).")
        for t in toks:
            m = re.match(r"DOCKER_(HOST|CONTEXT|CONFIG)=(.*)", t)
            if m and ambiente():
                checa_docker(m.group(2))
        exportados += toks[1:] if toks[:1] == ["export"] else []
        if nome == "cd" and len(av) > 1:
            dir_atual = os.path.normpath(os.path.join(dir_atual, os.path.expanduser(av[1])))
        saidas = alvos + ([a for a in av[1:] if not a.startswith("-")] if nome == "tee" else [])
        if ent and (nome in ("git", "gh") or fabrica(av) or nome in ("cat", "tee") and saidas
                    and not executados & set(map(os.path.basename, saidas))) \
                and not any(v in "\n".join(ent) for v in vivos):
            corpos.append("\n".join(ent))
        todas.update(m for m in mensagens(toks) if re.search(r"\s", m))
        # G1 por contrato, escrito por extenso: não é decisão humana, o gate-set.sh confere (§24)
        if g1_contrato(av):
            cortes.append(seg)
        if nome in LEITORES:
            cortes += [seg] if topo and not re.search(r"\$\(|`", seg) else []
            continue
        # git/gh em qualquer posição: o embrulho (strace, flock, find -exec...) não esconde
        viu = False
        for k, t in enumerate(toks):
            r = REMOTO.match(t)
            if r and not (k and re.fullmatch(r"-[a-zA-Z]*e|--rsh", toks[k - 1])) and not (
                    av and os.path.basename(av[0]) in INSTALA):
                julga_remoto(r.group(1), sem_redir(toks[k + 1:]), ent, xargs)
            if os.path.basename(t) == "git":
                solto = "xargs" in map(os.path.basename, toks[:k]) or any(re.search(r"[$`]|\{\}", a) for a in toks[k:])
                viu = julga_git(toks[k:], dir_atual, solto, toks[:k] + exportados) or viu
            elif os.path.basename(t) == "gh":
                viu = julga_gh(toks[k:]) or viu
        cortes += [seg] if viu else []
        mensagem.update(m for m in mensagens(toks) if re.search(r"\s", m) and not viu)

    def formas(texto, msgs):
        # entre aspas duplas, $(...) e crase executam: essa mensagem fica no texto
        return [next((q + m + q for q in "\"'" if q + m + q in texto
                      and (q == "'" or not re.search(r"\$\(|`", m))), "") for m in msgs]
    texto_piso = corta(corta(CMD, cortes), corpos)
    texto_piso = corta(texto_piso, formas(texto_piso, mensagem))
    TEXTO = corta(CMD, corpos)      # para FABER_CMDS_*: só sem mensagem e corpo de heredoc
    TEXTO = corta(TEXTO, formas(TEXTO, todas))
    piso(texto_piso)    # sem ansi(): o $'...' já chega decodificado ao argv (separa)
else:
    TEXTO = CMD
    piso(ansi(CMD))
    if re.search(r"\bgit\b[^\n]*\bpush\b", ansi(CMD)):
        checa_push(PALAVRAS_CMD)    # as regras novas de push valem também no texto bruto
    if re.search(r"state\.yaml", ansi(CMD), re.I) and re.search(
            r">|\b(tee|mv|cp|rm|dd|truncate|ln|install|rsync|sponge|node|ruby|python[\d.]*)\b"
            r"|\b(sed|perl|yq)\b[^\n]*\s-[a-zA-Z]*i|\bgit\b[^\n]*\b(checkout|restore)\b", ansi(CMD)):
        nega_state()
    if fc and fc.AUTONOMIA in ansi(CMD):
        decide("deny", "H1: a ativação do modo autônomo só muda por faber/scripts/autonomy.sh (§24).")
    if re.search(r"\bevidence\b", ansi(CMD)) and re.search(
            r"\b(rm|mv|shred|unlink|truncate)\b|\bsed\b[^\n]*\s-[a-zA-Z]*i|\s-delete\b", ansi(CMD)):
        nega_evidencia("evidence/")
    if re.search(r"\b(ssh|scp|sftp|rsync|mosh|autossh)\s|DOCKER_(HOST|CONTEXT)|\bdocker\b[^\n]*\s(-H|--host|-c|--context)\b",
                 ansi(CMD)) and ambiente():
        nega_remoto("não consegui separar um comando que cita máquina remota; escreva um mais simples")
    # find ... | xargs sh -c: o shell conta como quem grava, igual ao find -exec sh -c
    if re.search(r"\bxargs\b[^|;&\n]*\b((ba|z|da|k)?sh|eval)\b", ansi(CMD)):
        for m in re.finditer(r"\bfind\b[^|;&\n]*", CMD):
            try:
                if find_estado(separa(m.group()), cwd):
                    nega_state()
            except ValueError:
                pass    # aspas abertas: não é um find que se leia

# FABER_CMDS_DENY/CONFIRM valem sobre o texto sem mensagens e sem corpo de heredoc que vira
# arquivo ou mensagem: `git commit -m "docs: docker push só no CI"` não é docker push.
for rx in (fc.regexes(cfg, "FABER_CMDS_DENY") if fc else []):
    if rx.search(ansi(TEXTO)):
        decide("deny", f"H1: comando casa regra PROIBIDA de FABER_CMDS_DENY ({rx.pattern}) (§19).")

# 11. git reset --hard e git clean -f apagam, sem volta, trabalho não commitado
#     e as evidências da demanda. Ask; em bypass, deny (ninguém para confirmar).
if DESTRUTIVO:
    if BYPASS:
        decide("deny",
               f"H1 (modo bypass): {DESTRUTIVO} apaga trabalho não commitado e evidências "
               "sem volta — negado sem ninguém na tela. Use git stash, ou git restore/"
               "git checkout -- <arquivo> só no que precisa voltar.")
    decide("ask",
           f"H1: {DESTRUTIVO} apaga trabalho não commitado e evidências (faber/tasks/*/"
           "evidence) sem volta. Confirme só se não há nada a perder; git stash guarda "
           "antes (§19).")

# 6. Tokens que exigem confirmação (ex.: ref de HML) — ask por execução (§19).
#    Em bypass o Owner abriu mão da confirmação por execução: passa livre.
for tok in (fc.lista(cfg, "FABER_REFS_CONFIRM") if fc and not BYPASS else []):
    if tok and tok in ansi(cmd):
        decide("ask",
               f"H1: comando contém '{tok}' (FABER_REFS_CONFIRM — ambiente remoto). "
               f"Exige confirmação explícita de {OWNER_NOME}, por execução (§19).")
for rx in (fc.regexes(cfg, "FABER_CMDS_CONFIRM") if fc and not BYPASS else []):
    if rx.search(ansi(TEXTO)):
        decide("ask",
               f"H1: comando casa regra de confirmação ({rx.pattern}, FABER_CMDS_CONFIRM) "
               f"— exige confirmação explícita de {OWNER_NOME} (§19).")

# 7. Bypass do H2 via shell: escrita em paths protegidos com utilitários de
#    shell em vez de Write/Edit. Ask (tolera falso positivo de leitura); em
#    bypass, deny — sem ninguém para confirmar, o guarda-vidas fica de pé.
paths = [".github/workflows/", ".claude/settings.json", ".claude/hooks/", "faber/config/faber.env"]
paths += (fc.lista(cfg, "FABER_PROTECTED_PATHS") if fc else [])
paths += (fc.lista(cfg, "FABER_SECRET_FILES") if fc else [".env", ".env.local"])
if re.search(r"\.ssh/|faber/autonomy", ansi(cmd)) and ambiente():   # o alias e o contrato que o Owner aprovou
    paths += [".ssh/", "faber/autonomy/contract.yaml"]
mig = (cfg.get("FABER_MIGRATIONS_DIR") or "").strip("/")
if mig:
    paths.append(mig + "/")
# como componente de caminho: '.env' não casa '.env.example' nem 'foo.env'
PATHS_H2 = re.compile("|".join(r"(?<![\w.-])" + re.escape(p) + ("" if p.endswith("/") else r"(?![\w.-])")
                               for p in paths if p))
# Redirecionamentos inofensivos (2>/dev/null, >&2, &>/dev/null) não são escrita.
REDIR_INOFENSIVO = re.compile(r"(?:\d|&)?>{1,2}\s*(?:/dev/null\b|&\d)")
ESCRITA_SHELL = re.compile(
    r"\bsed\s+-[a-zA-Z]*i"
    r"|\btee\b|\bmv\b|\bcp\b|\brm\b|\btruncate\b|\bdd\b"
    r"|\bopen\([^)]*['\"][wa]")
if CMDS is None:
    escrita_h2 = PATHS_H2.search(ansi(cmd)) and (
        ESCRITA_SHELL.search(ansi(cmd)) or re.search(r">{1,2}", REDIR_INOFENSIVO.sub(" ", ansi(cmd))))
else:   # por comando: redirecionamento PARA o path, ou comando que não é leitor com um
    # utilitário que escreve em qualquer posição (flock cp, find -exec rm) e o path no argv;
    # via xargs, basta a linha citar o path
    linha_h2 = any(cita(av, toks, alvos, ent, PATHS_H2) for av, alvos, _, toks, ent, *_ in CMDS)

    def escreve_h2(av, alvos, seg, toks, xargs):
        if any(PATHS_H2.search(a) for a in alvos):
            return True
        if not av or leitor(av):
            return False
        fora = set(mensagens(toks))
        escreve = re.search(r"\bopen\([^)]*['\"][wa]", seg) or any(
            os.path.basename(t) in ("tee", "mv", "cp", "rm", "truncate", "dd")
            or (os.path.basename(t) == "sed" and curta(toks[k + 1:], "i")) for k, t in enumerate(toks))
        return escreve and (xargs and linha_h2 or any(PATHS_H2.search(a) for a in toks if a not in fora))
    escrita_h2 = any(escreve_h2(av, alvos, seg, toks, xargs) for av, alvos, seg, toks, _, _, xargs, _ in CMDS)
if paths and escrita_h2:
    if BYPASS:
        decide("deny",
               "H1 (modo bypass): escrita via shell em path protegido pelo H2 (workflows, "
               "hooks/settings/config da fábrica, secrets, migrations, FABER_PROTECTED_PATHS) "
               "é negada — sem ninguém na tela para confirmar. Para ler, use Read/Grep; para "
               "escrever, use Write/Edit (valem as regras do H2). Se a mudança for mesmo "
               f"necessária, registre-a como pendência para {OWNER_NOME} no próximo gate e siga.")
    decide("ask",
           "H1: possível escrita via shell em path protegido pelo H2 (workflows, hooks/"
           "settings/config da fábrica, secrets, migrations, FABER_PROTECTED_PATHS). Se "
           "for apenas leitura, confirme; escrita nesses paths segue as regras do H2 (§13-H2).")

# 8. Gates humanos: registrar G1/G6/G8 como 'approved' via gate-set só pode
#    expressar decisão do Owner — o ask abaixo É essa decisão. Vale também em
#    bypass: é aqui que a sessão deve parar e esperar o humano.
def roda(script):
    """Argumentos depois do script em qualquer posição do argv (bash -eo pipefail x.sh,
    . x.sh, flock f x.sh); leitor só cita o nome."""
    for av, _, _, _, _, _, xargs, _ in CMDS or []:
        if av and os.path.basename(av[0]) not in LEITORES:
            for k, a in enumerate(av):
                if os.path.basename(a) in (script, script + ".sh"):
                    # argumento que só se resolve na execução: valem as palavras do texto todo
                    solto = xargs or any(re.search(r"[$`]|\{\}", x) for x in av[k + 1:])
                    yield av[k + 1:] + (PALAVRAS_CMD if solto else [])


if GATE or any(set(a) & {"G1", "G6", "G8"} and "approved" in a and not g1_contrato(["faber/scripts/gate-set.sh"] + a)
               for a in roda("gate-set")):
    decide("ask",
           "H1: registro de gate HUMANO (G1/G6/G8) como 'approved' — confirmar este "
           f"diálogo é a aprovação de {OWNER_NOME} (§15/§19). "
           "CTO sem ordem explícita do Owner: cancele.")

# 9. workflow_unlock também é decisão do Owner (§19): sem este ask, o agente
#    se autorizaria a editar workflows — e em bypass nada mais o impediria.
if UNLOCK or any("--revoke" not in a for a in roda("workflow-unlock")):
    if BYPASS and ambiente():
        decide("deny",
               "H1 (modo autônomo): workflow_unlock é decisão humana e não há ninguém na tela. Bloqueie a "
               f"demanda (transition.sh ... blocked --reason) e registre o pedido para {OWNER_NOME}.")
    decide("ask",
           "H1: workflow_unlock libera a edição de .github/workflows/ na demanda — "
           f"confirmar este diálogo é a autorização de {OWNER_NOME} (§19). "
           "CTO sem ordem explícita do Owner: cancele.")

# 10. "Pode ir" do modo autônomo (§24): confirmar o diálogo É a aprovação do contrato.
if INICIO or any("start" in a for n in ("autonomy", "autonomy.py") for a in roda(n)):
    decide("ask",
           "H1: autonomy.sh start liga o modo autônomo — confirmar este diálogo é o \"pode ir\" de "
           f"{OWNER_NOME} para o contrato (entregas, máquina, testes e ajustes do faber.env que o "
           "autonomy.sh check resumiu). CTO sem ordem explícita do Owner: cancele.")

if AVISO:
    fc.avisa(cwd, *AVISO)
sys.exit(0)
PYEOF
