"""faber_config.py — leitor de faber/config/faber.env para os hooks.

Parser mínimo (sem dependências): linhas KEY="valor" ou KEY=valor; ignora
comentários e linhas vazias; remove comentário inline após o valor quotado.
Nunca faz `source` (sem execução de shell). Defaults idênticos aos de
faber/scripts/lib/config.sh — manter os dois em sincronia.
"""
import json
import os
import re
import subprocess
import sys
from datetime import datetime

DEFAULTS = {
    "FABER_PROJECT": "Projeto",
    "FABER_OWNER": "owner",
    "FABER_OWNER_NAME": "Owner",
    "FABER_LANG": "pt-BR",
    "FABER_REMOTE": "origin",
    "FABER_TRUNK": "develop",
    "FABER_MAIN": "main",
    "FABER_WORKTREES": "on",
    "FABER_INTERACTION": "gates",
    "FABER_BYPASS": "on",
    "FABER_GH": "on",
    "FABER_GH_REPO": "",
    "FABER_BOARD": "off",
    "FABER_SPECS_DIR": "specs",
    "FABER_CMD_LINT": "npm run lint",
    "FABER_CMD_BUILD": "npm run build",
    "FABER_CMD_TEST": "npm run test",
    "FABER_E2E": "off",
    "FABER_CMD_E2E": "npx playwright test",
    "FABER_E2E_CMD_REGEX": r"playwright\S*\s+test\b",
    "FABER_E2E_SUMMARY_REGEX": r"\d+\s+passed\b",
    "FABER_E2E_FAIL_REGEX": r"\d+\s+failed\b",
    "FABER_MIGRATIONS_DIR": "",
    "FABER_MIGRATION_CHECKS": "",
    "FABER_PROTECTED_PATHS": "",
    "FABER_SECRET_FILES": ".env,.env.local",
    "FABER_REFS_DENY": "",
    "FABER_REFS_CONFIRM": "",
    "FABER_CMDS_DENY": "",
    "FABER_CMDS_CONFIRM": "",
    "FABER_SONAR": "off",
    "FABER_SONAR_PROJECT_KEY": "",
    "FABER_LOCAL_ENV": "off",
    "FABER_DESIGN_SYSTEM": "off",
    "FABER_DASHBOARD": "off",
    "FABER_GUARDS_BLOCK": "",
}

# Configuração de lint (pelo nome do arquivo). Build e
# teste (pyproject.toml, tsconfig, vite, jest, playwright) ficam de fora de propósito.
LINT_CFG = re.compile(
    r"^(\.(eslintrc|prettierrc|stylelintrc|markdownlintrc)(\.[\w-]+)*(\.(c|m)?js|\.jsonc?|\.ya?ml|\.toml)?"
    r"|(eslint|prettier|stylelint|commitlint|oxlint)\.config(\.[\w-]+)*\.(c|m)?[jt]s"
    r"|\.(eslint|prettier|stylelint|markdownlint)ignore|\.?biome\.jsonc?|\.?ruff\.toml|\.shellcheckrc"
    r"|\.golangci\.ya?ml|\.rubocop\.yml|\.swiftlint\.yml|phpcs\.xml(\.dist)?|\.flake8|\.pylintrc)$", re.I)

_LINHA = re.compile(r'^\s*(?:export\s+)?([A-Z_][A-Z0-9_]*)\s*=\s*(.*)$')


def git_root(cwd):
    try:
        r = subprocess.run(["git", "rev-parse", "--show-toplevel"], cwd=cwd,
                           capture_output=True, text=True, timeout=5)
        return r.stdout.strip() if r.returncode == 0 else None
    except Exception:
        return None


def _valor(bruto):
    bruto = bruto.strip()
    if not bruto:
        return ""
    if bruto[0] in "\"'":
        q = bruto[0]
        fim = bruto.find(q, 1)
        return bruto[1:fim] if fim > 0 else bruto[1:]
    return bruto.split("#", 1)[0].strip()


def carregar(cwd=None):
    """Devolve dict com DEFAULTS sobrescritos pelo faber.env encontrado."""
    cfg = dict(DEFAULTS)
    cwd = cwd or os.getcwd()
    candidatos = []
    root = git_root(cwd)
    if root:
        candidatos.append(os.path.join(root, "faber", "config", "faber.env"))
    pd = os.environ.get("CLAUDE_PROJECT_DIR")
    if pd:
        candidatos.append(os.path.join(pd, "faber", "config", "faber.env"))
    candidatos.append(os.path.join(cwd, "faber", "config", "faber.env"))
    for p in candidatos:
        if os.path.isfile(p):
            try:
                with open(p, encoding="utf-8") as fh:
                    for linha in fh:
                        if not linha.strip() or linha.lstrip().startswith("#"):
                            continue
                        m = _LINHA.match(linha)
                        if m:
                            cfg[m.group(1)] = _valor(m.group(2))
            except OSError:
                pass
            cfg["_path"] = p
            cfg["_root"] = root or os.path.dirname(os.path.dirname(os.path.dirname(p)))
            return cfg
    cfg["_path"] = None
    cfg["_root"] = root
    return cfg


def lista(cfg, chave):
    """Lista separada por vírgula → itens não vazios."""
    return [i.strip() for i in (cfg.get(chave) or "").split(",") if i.strip()]


def regexes(cfg, chave):
    """Lista de regex separadas por ' ;; ' → padrões compilados válidos."""
    out = []
    for bruto in (cfg.get(chave) or "").split(";;"):
        bruto = bruto.strip()
        if not bruto:
            continue
        try:
            out.append(re.compile(bruto, re.I))
        except re.error:
            pass
    return out


def ligado(cfg, chave):
    return str(cfg.get(chave, "")).strip().lower() in ("on", "true", "1", "sim", "yes")


def em_bypass(data, cfg):
    """Sessão em modo bypass (permission_mode=bypassPermissions) E a fábrica
    honra o modo (FABER_BYPASS=on, o padrão). Nesse caso H1/H2 não pedem
    confirmação: o que seria 'ask' vira passagem livre ou deny — exceto o
    registro de gate humano (G1/G6/G8), que continua 'ask'."""
    return (data or {}).get("permission_mode") == "bypassPermissions" \
        and ligado(cfg, "FABER_BYPASS")


# Contrato de autonomia ativo (faber/scripts/autonomy.sh start): o registro fica no
# diretório comum do git e traz a cópia do contrato que o Owner aprovou.
AUTONOMIA = "faber-autonomy.json"
CONTRATO = re.compile(r"(^|/)faber/autonomy/contract\.yaml$", re.I)
# evidência da demanda ou do bootstrap: a pasta e o que há nela
EVIDENCIA = re.compile(r"(^|/)faber/(tasks/[^/]+|bootstrap)/evidence(/|$)", re.I)


def autonomia(cwd):
    """O registro de ativação, ou None. Procura também no projeto da sessão e no do
    próprio hook: um `cd /tmp` não desliga as restrições do modo."""
    for d in dict.fromkeys((cwd, os.environ.get("CLAUDE_PROJECT_DIR"), os.path.dirname(os.path.abspath(__file__)))):
        if not d or not os.path.isdir(d):
            continue
        try:
            r = subprocess.run(["git", "rev-parse", "--git-common-dir"], cwd=d,
                               capture_output=True, text=True, timeout=5)
            p = os.path.join(d, r.stdout.strip(), AUTONOMIA)
            if r.returncode or not os.path.isfile(p):
                continue
        except Exception:
            continue
        try:
            with open(p, encoding="utf-8") as fh:
                rec = json.load(fh)
            if isinstance(rec["contract"]["environment"], dict):
                return rec
        except Exception:
            pass
        # ligado mas ilegível: falha fechada, sem máquina remota liberada
        return {"contract": {"environment": {"kind": "this-machine"}}}
    return None


def branches_protegidas(cfg):
    """Trunk e main, nas variantes de caixa mais comuns."""
    nomes = set()
    for b in (cfg.get("FABER_TRUNK"), cfg.get("FABER_MAIN")):
        if b:
            nomes.update({b, b.lower(), b.capitalize()})
    nomes.update({"main", "master"})
    return sorted(nomes)


def bloqueia(cfg, slug):
    """O slug já bloqueia (está em FABER_GUARDS_BLOCK); fora da lista, só avisa."""
    return slug in lista(cfg, "FABER_GUARDS_BLOCK")


def avisa(cwd, slug, msg):
    """Libera a ação com AVISO[slug]: o modelo vê (additionalContext) e, na branch
    feature/TASK-N com a pasta da demanda, a linha vai para o log.md dela. Sai com 0."""
    linha = f"AVISO[{slug}]: {msg}"
    try:
        r = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=cwd,
                           capture_output=True, text=True, timeout=5)
        m = re.match(r"feature/(TASK-\d+)$", r.stdout.strip())
        pasta = m and os.path.join(git_root(cwd) or "", "faber", "tasks", m.group(1))
        if pasta and os.path.isdir(pasta):
            with open(os.path.join(pasta, "log.md"), "a", encoding="utf-8") as f:
                f.write(f"- {datetime.now().astimezone().isoformat(timespec='seconds')} {linha}\n")
    except Exception:
        pass
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
                                             "additionalContext": linha}}))
    sys.exit(0)
