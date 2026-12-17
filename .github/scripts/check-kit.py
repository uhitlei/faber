#!/usr/bin/env python3
"""check-kit.py <repo>: what the shell suites cannot see in the kit's text.
References, agent/command/skill headers, en x pt-BR parity, python syntax
(files and heredocs in .sh) and hidden unicode. Exit 1 with one line per failure."""
import collections, os, re, subprocess, sys
import yaml

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
ls = subprocess.run(["git", "-C", root, "ls-files", "-co", "--exclude-standard", "-z"], capture_output=True, text=True)
if ls.returncode:
    sys.exit(f"check-kit: {root} is not a git repository")
arqs = sorted(f for f in ls.stdout.split("\0") if f and os.path.isfile(os.path.join(root, f)))
falhas = []
falha = lambda f, msg: falhas.append(f"{f}: {msg}")

def ler(f):
    try:
        return open(os.path.join(root, f), encoding="utf-8").read()
    except (UnicodeDecodeError, OSError):
        return None

# hidden unicode (tags, bidi, zero-width); ZWJ, VS16 and a leading BOM pass
INVIS = re.compile("[%s]" % "".join(chr(a) + "-" + chr(b) for a, b in ((0xE0000, 0xE007F), (0x202A, 0x202E), (0x2066, 0x2069),
                                                             (0x200B, 0x200B), (0x2060, 0x2060), (0x180E, 0x180E), (0xFEFF, 0xFEFF))))
HEREDOC = re.compile(r"<<-?'(PY|PYEOF)'[^\n]*\n(.*?)^\1$", re.S | re.M)
for f in arqs:
    t = ler(f)
    if t is None:
        continue
    for m in INVIS.finditer(t):
        if m.start() or m.group() != chr(0xFEFF):
            falha(f, f"hidden character U+{ord(m.group()):04X} on line {t.count(chr(10), 0, m.start()) + 1}")
    # bash 3.2 in a UTF-8 locale takes the byte after $var as part of the name: ${var} there
    for m in re.finditer(r"(?<!\\)\$[A-Za-z_][A-Za-z0-9_]*(?=[^\x00-\x7f])", t) if f.endswith(".sh") else ():
        falha(f, f"{m.group()} glued to a non-ASCII character on line {t.count(chr(10), 0, m.start()) + 1}, use braces")
    corpos = [(1, t)] if f.endswith(".py") else [(t.count("\n", 0, m.start()) + 2, m.group(2)) for m in HEREDOC.finditer(t)] if f.endswith(".sh") else []
    for ini, src in corpos:
        try:
            compile(src, f, "exec")
        except SyntaxError as e:
            falha(f, f"python syntax: {e.msg} (line {ini + (e.lineno or 1) - 1})")

# the installed tree per language: kit + optional modules, shared + lang/<l>
P = "plugins/faber/"
BASES = re.compile(rf"^{P}(?:kit|optional/[\w-]+)/(shared|lang/(en|pt-BR))/(.*)$")
arvore, docs = {"en": set(), "pt-BR": set()}, {"en": {}, "pt-BR": {}}
for f in arqs:
    m = BASES.match(f)
    if m:
        for lang in ([m.group(2)] if m.group(2) else ["en", "pt-BR"]):
            arvore[lang].add(m.group(3))
        if m.group(2) and f.endswith(".md"):
            docs[m.group(2)][f.split("/lang/", 1)[0] + "/" + m.group(3)] = f

def fm(f, t):
    m = re.match(r"---\n(.*?)\n---\n", t, re.S)
    try:
        return yaml.safe_load(m.group(1)) if m else None
    except yaml.YAMLError:
        return None

REFS = [(r"faber/scripts/([\w./-]+\.(?:sh|py))\b", "faber/scripts/{}"), (r"\.claude/hooks/([\w.-]+\.(?:sh|py))\b", ".claude/hooks/{}"),
        (r"faber/templates/([\w./-]+\.(?:md|ya?ml|sql))\b", "faber/templates/{}"), (r"(?<![\w/.-])/(faber-[a-z-]+)", ".claude/commands/{}.md"),
        (r"[Ss]kill `([a-z0-9-]+)`|`([a-z0-9-]+)` skill\b", ".claude/skills/{}/SKILL.md"),
        (r"(?:ARQUITETURA|ARCHITECTURE)(?:\.md`?)? §(\d+)", "faber/ARCHITECTURE.md#{}"), (r"CLAUDE\.md`? §(\d+)", "CLAUDE.md#{}")]
PARIDADE = {
    "frontmatter keys": lambda t: sorted(re.findall(r"^([\w-]+):", (re.match(r"---\n(.*?)\n---\n", t, re.S) or re.match("", "")).group(0), re.M)),
    "@@FABER_*@@": lambda t: sorted(collections.Counter(re.findall(r"@@FABER_[A-Z_]+@@", t)).items()),
    "FABER_* keys": lambda t: sorted(set(re.findall(r"\bFABER_[A-Z0-9_]+\b", t))),
    "faber/scripts": lambda t: sorted(set(re.findall(r"faber/scripts/[\w./-]+", t))),
    "evidence slugs": lambda t: sorted(set(re.findall(r"evidence\.sh\s+\S+\s+([a-z0-9-]+)\s+--", t))),
    "code fences": lambda t: t.count("```"),
    "headings": lambda t: len(re.findall(r"^#+ ", t, re.M)),
}
for lang in ("en", "pt-BR"):
    txt = {k: ler(f) for k, f in docs[lang].items()}
    for k, f in docs[lang].items():
        t = txt[k]
        for rx, alvo in REFS:
            for g in set(re.findall(rx, t)):
                nome = next(x for x in g if x) if isinstance(g, tuple) else g
                caminho, _, sec = alvo.format(nome).partition("#")
                arq = next((v for kk, v in txt.items() if kk.endswith("/" + caminho)), None) if sec else None
                if (caminho not in arvore[lang]) or (sec and not re.search(rf"^## {sec}\. ", arq or "", re.M)):
                    falha(f, f"broken reference {alvo.format(nome)}")
        cab = fm(f, t)
        tipo = re.search(r"\.claude/(agents|commands)/[^/]+$|\.claude/(skills)/[^/]+/SKILL\.md$", f)
        tipo = tipo and (tipo.group(1) or tipo.group(2))
        if tipo and cab is None:
            falha(f, "no YAML frontmatter")
        elif tipo:
            nome = os.path.basename(os.path.dirname(f)) if tipo == "skills" else os.path.basename(f)[:-3]
            precisa = {"agents": ("name", "description", "tools", "model"), "commands": ("description",), "skills": ("name", "description")}[tipo]
            falta = [c for c in precisa if not cab.get(c)]
            if falta:
                falha(f, f"frontmatter without {', '.join(falta)}")
            if tipo != "commands" and cab.get("name") not in (None, nome):
                falha(f, f"name '{cab.get('name')}' differs from '{nome}'")
            if tipo == "agents" and cab.get("model") not in ("opus", "sonnet", "haiku", "inherit"):
                falha(f, f"model '{cab.get('model')}' is not opus/sonnet/haiku/inherit")
for k in sorted(set(docs["en"]) ^ set(docs["pt-BR"])):
    falha((docs["en"].get(k) or docs["pt-BR"][k]), "exists in one language only")
for k in sorted(set(docs["en"]) & set(docs["pt-BR"])):
    a, b = ler(docs["pt-BR"][k]), ler(docs["en"][k])
    for nome, fn in PARIDADE.items():
        if fn(a) != fn(b):
            falha(docs["en"][k], f"{nome} differ from pt-BR: pt {fn(a)} x en {fn(b)}")

print("\n".join(falhas) or f"check-kit: ok ({len(arqs)} files)")
sys.exit(1 if falhas else 0)
