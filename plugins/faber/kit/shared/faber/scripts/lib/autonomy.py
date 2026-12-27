"""Contrato de autonomia (/faber-bypass): validar, ativar, desligar e conferir.

O contrato (faber/autonomy/contract.yaml) é commitado. A ativação ("pode ir" do Owner)
fica fora do git, em <git-common-dir>/faber-autonomy.json: vale para todos os worktrees
desta máquina e um clone novo não nasce autônomo. O H1 e o H2 leem esse registro
(faber_config.autonomia); mudar o contrato depois da ativação o invalida.
"""
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
from datetime import datetime
from pathlib import Path

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from requirements import digest, evaluate, output_hashes, read

RECORD = "faber-autonomy.json"      # o mesmo nome em .claude/hooks/faber_config.py
CONTRACT = "faber/autonomy/contract.yaml"
TESTS = ("unit", "e2e", "load", "security", "database", "connection")
KEYS = {"version", "scope", "screens", "owner_login", "merge", "environment", "services", "tests", "limits", "config"}
# do faber.env, o contrato só ajusta comandos e módulos de teste: nunca owner, branches nem travas
CONFIG_OK = re.compile(r"FABER_(CMD_[A-Z0-9_]+|E2E[A-Z_]*|LOCAL_ENV|DESIGN_SYSTEM)")
ALIAS = re.compile(r"[A-Za-z][A-Za-z0-9_-]*(\.[A-Za-z][A-Za-z0-9_-]*)*")
REVISAO = ("code-review", "validation", "my-review")


class Invalid(ValueError):
    pass


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def git(root, *args):
    r = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True)
    if r.returncode:
        raise Invalid(f"git {args[0]}: {r.stderr.strip()}")
    return r.stdout.strip()


def record_path(root):
    return (Path(root) / git(root, "rev-parse", "--git-common-dir")).resolve() / RECORD


def record(root):
    try:
        rec = json.loads(record_path(root).read_text(encoding="utf-8"))
        return rec if isinstance(rec, dict) else None
    except (OSError, ValueError):
        return None


def sealed(root):
    """Selo do pacote de requisitos desta árvore. Não relê as fontes: podem estar fora do git
    (transcrição) e faltar num worktree; elas foram conferidas na ativação."""
    base = Path(root) / "faber" / "bootstrap"
    manifest = read(base / "requirements" / "delivery.json")
    if manifest.get("outputs") != output_hashes(base):
        raise Invalid("PRD/BRD mudaram depois do selo")
    return digest(manifest)


def active(root):
    """O registro de ativação, se o contrato desta árvore ainda é o que o Owner aprovou."""
    rec = record(root)
    if not rec:
        raise Invalid("modo autônomo desligado (ative com /faber-bypass)")
    path = Path(root) / CONTRACT
    if not path.is_file():
        raise Invalid(f"esta árvore não tem {CONTRACT}: a branch saiu do trunk antes do merge do contrato")
    if sha(path) != rec.get("hash"):
        raise Invalid("o contrato mudou depois do \"pode ir\": o Owner precisa ativar de novo (/faber-bypass)")
    try:
        ok = sealed(root) == rec["contract"]["scope"]["requirements_hash"]
    except (OSError, ValueError, yaml.YAMLError) as exc:
        raise Invalid(f"requisitos do contrato: {exc}")
    if not ok:
        raise Invalid("os requisitos mudaram depois do \"pode ir\": o contrato não os cobre mais")
    return rec


def approve_g1(root, state, delivery, task_dir):
    """Condições do G1 por contrato; devolve o que o gate registra para auditoria."""
    rec = active(root)
    if delivery not in rec["contract"]["scope"]["deliveries"]:
        raise Invalid(f"--delivery '{delivery or ''}' não está no contrato ({', '.join(rec['contract']['scope']['deliveries'])})")
    # sem pessoa no G1, a demanda precisa se amarrar ao que o Owner aprovou
    spec = Path(task_dir) / "spec.md"
    citados = set(re.findall(r"\bREQ-[\w-]*\w", spec.read_text(encoding="utf-8"))) if spec.is_file() else set()
    model = read(Path(root) / "faber" / "bootstrap" / "requirements" / "model.yaml")
    fora = citados - {r.get("id") for r in model.get("requirements") or []}
    if not citados or fora:
        raise Invalid(f"spec.md cita requisito fora do modelo aprovado: {', '.join(sorted(fora))}" if fora
                      else "spec.md não cita nenhum REQ do modelo aprovado: sem isso a demanda está fora do contrato")
    voltas = sum(1 for h in state.get("history") or []
                 if (h or {}).get("to_state") == "in-development" and h.get("from_state") in REVISAO)
    if voltas >= 2:     # aprovar de novo zeraria o teto de voltas do gate-check
        raise Invalid("a demanda já voltou da revisão 2 vezes: daqui em diante só o Owner aprova o G1")
    return {"contract_hash": rec["hash"], "delivery": delivery}


def problems(c, env):
    """Erros de forma e de decisão em aberto no contrato."""
    out = []
    bad = out.append

    def text(v):
        return isinstance(v, str) and bool(v.strip()) and "{{" not in v

    def block(name):
        v = c.get(name)
        if not isinstance(v, dict):
            bad(f"{name}: bloco ausente")
        return v if isinstance(v, dict) else {}

    if c.get("version") != 1:
        bad("version: deve ser 1")
    for k in sorted(set(map(str, c)) - KEYS):
        bad(f"{k}: chave fora do contrato")
    scope = block("scope")
    ds = scope.get("deliveries")
    if not isinstance(ds, list) or not ds or any(not isinstance(d, str) or not re.fullmatch(r"[\w.-]+", d) for d in ds):
        bad("scope.deliveries: lista das entregas, ex.: [V1, V2]")
    if not isinstance(scope.get("out_of_scope"), list) or not all(map(text, scope["out_of_scope"])):
        bad("scope.out_of_scope: liste o que ficou de fora ([] se nada)")
    if c.get("screens") not in ("provided", "free", "none"):
        bad("screens: provided (existem), free (o Faber decide) ou none (sem interface)")
    if not text(c.get("owner_login")):
        bad("owner_login: login do Owner no GitHub")
    merge = block("merge")
    if merge.get("into") != env["FABER_TRUNK"]:
        bad(f"merge.into: deve ser {env['FABER_TRUNK']} (FABER_TRUNK)")
    if merge.get("trunk_deploys_to") not in ("none", "staging"):
        bad("merge.trunk_deploys_to: none ou staging; se o trunk publica em produção, o modo não liga")
    e = block("environment")
    if e.get("kind") not in ("this-machine", "remote"):
        bad("environment.kind: this-machine ou remote")
    if type(e.get("dedicated")) is not bool:
        bad("environment.dedicated: true ou false, confirmado pelo Owner")
    if not text(e.get("validate_at")):
        bad("environment.validate_at: como o Owner abre a homologação para validar")
    if e.get("kind") == "remote":
        if not isinstance(e.get("ssh_alias"), str) or not ALIAS.fullmatch(e["ssh_alias"]):
            bad("environment.ssh_alias: um alias do ~/.ssh/config, nunca IP, usuário@ ou chave")
        if not isinstance(e.get("workdir"), str) or not re.fullmatch(r"(/[\w.-]+)+", e["workdir"]) or ".." in e["workdir"].split("/"):
            bad("environment.workdir: pasta absoluta do projeto na máquina")
    elif e.get("ssh_alias") or e.get("dedicated"):
        bad("environment: em this-machine não há ssh_alias, e dedicated é false (é a máquina de uso da pessoa)")
    for s in c.get("services") or []:
        if not isinstance(s, dict) or not text(s.get("name")) or any(
                not isinstance(n, str) or not re.fullmatch(r"[A-Z][A-Z0-9_]*", n) for n in s.get("secrets") or []):
            bad("services: {name, secrets: [NOME_DA_VARIAVEL]} — segredo só por nome, nunca o valor")
    tests = block("tests")
    if set(tests) != set(TESTS):
        bad(f"tests: exatamente {', '.join(TESTS)}")
    for name in TESTS:
        t = tests.get(name)
        t = t if isinstance(t, dict) else {}
        if t.get("status") not in ("required", "na"):
            bad(f"tests.{name}: required ou na")
        elif t["status"] == "na" and not text(t.get("reason")):
            bad(f"tests.{name}: na exige reason")
        elif t["status"] == "required" and name == "load" and not text(t.get("target")):
            bad("tests.load: required exige target (ex.: p95 < 500 ms com 50 usuários)")
    limits = block("limits")
    for k in ("max_failures_in_a_row", "spike_timebox_minutes"):
        if type(limits.get(k)) is not int or limits[k] < 1:
            bad(f"limits.{k}: inteiro positivo")
    cfg = c.get("config") or {}
    if not isinstance(cfg, dict):
        bad("config: mapa FABER_*: valor")
        cfg = {}
    for k, v in cfg.items():
        if not CONFIG_OK.fullmatch(str(k)):
            bad(f"config.{k}: o contrato só ajusta FABER_CMD_*, FABER_E2E*, FABER_LOCAL_ENV e FABER_DESIGN_SYSTEM")
        elif not isinstance(v, str) or re.search(r'["$`\r\n]|\\$', v):     # o faber.env é lido por `source`
            bad(f"config.{k}: texto entre aspas, sem \", $, crase nem quebra de linha")
    return out


def pending(root, c):
    """Requisitos: completos, selados, sem NENHUMA pergunta aberta e iguais aos do contrato."""
    base = Path(root) / "faber" / "bootstrap"
    report = evaluate(base)
    out = [f"requisitos: {e}" for e in report["errors"]]
    try:
        model = read(base / "requirements" / "model.yaml")
        for group in ("questions", "conflicts", "assumptions"):
            out += [f"requisitos: {r.get('id')} em aberto ({group}): {r.get('statement')}"
                    for r in model.get(group) or [] if isinstance(r, dict) and r.get("status") == "open"]
        if report["ready"]:
            manifest = read(base / "requirements" / "delivery.json")
            if manifest.get("input_hash") != report["input_hash"]:
                out.append("requisitos: selo desatualizado; sele de novo")
            seal, scope = sealed(root), c.get("scope")
            if not isinstance(scope, dict) or scope.get("requirements_hash") != seal:
                out.append(f"scope.requirements_hash: o selo atual é {seal}")
    except (OSError, ValueError, yaml.YAMLError) as exc:
        out.append(f"requisitos: {exc}")
    return out


def run(*args, timeout=30):
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout, r.stderr.strip()
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 127, "", str(exc)


def protected_main(repo, main):
    """A branch de produção só recebe PR: ruleset ou proteção clássica."""
    rc, out, _ = run("gh", "api", f"repos/{repo}/rules/branches/{main}")
    try:
        if rc == 0 and any(r.get("type") == "pull_request" for r in json.loads(out)):
            return True
        rc, out, _ = run("gh", "api", f"repos/{repo}/branches/{main}/protection")
        return rc == 0 and bool(json.loads(out).get("required_pull_request_reviews"))
    except (ValueError, AttributeError, TypeError):
        return False


def surroundings(c, env):
    """O que só se sabe olhando: configuração, GitHub e a máquina."""
    out = []
    if env["FABER_TRUNK"] == env["FABER_MAIN"]:
        out.append("FABER_TRUNK e FABER_MAIN são a mesma branch: o merge automático cairia em produção")
    if env["FABER_BYPASS"] != "on":
        out.append("FABER_BYPASS=off: os hooks ignoram o modo da sessão")
    if env["FABER_INTERACTION"] == "step-by-step":
        out.append("FABER_INTERACTION=step-by-step para a cada passo; o modo exige gates")
    if env["FABER_GH"] != "on":
        out.append("FABER_GH=off: a fila e o merge do modo dependem do GitHub")
    elif not env.get("REPO") or not protected_main(env["REPO"], env["FABER_MAIN"]):
        out.append(f"{env['FABER_MAIN']} sem proteção confirmada no GitHub: exija PR para ela (ruleset ou branch protection)")
    e = c.get("environment")
    if isinstance(e, dict) and e.get("kind") == "remote":
        w = shlex.quote(e["workdir"])
        rc, _, err = run("ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", e["ssh_alias"], f"test -d {w} && test -w {w}")
        if rc:
            out.append(f"ambiente: não consegui escrever em {e['workdir']} de '{e['ssh_alias']}' por ssh ({err or f'exit {rc}'})")
    return out


def load(root):
    path = Path(root) / CONTRACT
    if not path.is_file():
        raise Invalid(f"{CONTRACT} não existe; parta de faber/templates/contract.template.yaml")
    return read(path)


def check(root, env):
    c = load(root)
    out = problems(c, env)
    out += pending(root, c)
    # o ambiente só é sondado com o contrato bem formado (o alias vai para o ssh)
    return c, out + (surroundings(c, env) if not out else [])


def summary(c):
    e, t = c["environment"], c["tests"]
    maquina = "esta máquina" if e["kind"] == "this-machine" else \
        f"{e['ssh_alias']}:{e['workdir']} ({'dedicada: pode apagar tudo' if e['dedicated'] else 'compartilhada: só a pasta do projeto'})"
    linhas = [f"entregas:     {', '.join(c['scope']['deliveries'])}",
              f"fora:         {'; '.join(c['scope']['out_of_scope']) or 'nada'}",
              f"telas:        {c['screens']}",
              f"ambiente:     {maquina}",
              f"homologação:  {e['validate_at']}",
              f"testes:       {', '.join(k for k in TESTS if t[k]['status'] == 'required') or 'nenhum'}",
              f"dispensados:  {'; '.join(k + ' (' + t[k]['reason'] + ')' for k in TESTS if t[k]['status'] == 'na') or 'nenhum'}"]
    return "\n".join(linhas + [f"faber.env:    {k}=\"{v}\"" for k, v in (c.get("config") or {}).items()])


def apply_config(path, cfg):
    """Grava os ajustes do contrato no faber.env, mantendo os comentários; True se mudou."""
    antes = path.read_text(encoding="utf-8")
    linhas = antes.splitlines()
    for k, v in cfg.items():
        nova, achou = f'{k}="{v}"', False
        for i, l in enumerate(linhas):
            m = re.match(rf'\s*(?:export\s+)?{k}=(?:"[^"]*"|\'[^\']*\'|[^\s#]*)(\s+#.*)?\s*$', l)
            if m:
                linhas[i], achou = nova + (m.group(1) or ""), True
        if not achou:
            linhas.append(nova)
    depois = "\n".join(linhas) + "\n"
    if depois != antes:
        path.write_text(depois, encoding="utf-8")
    return depois != antes


def start(root, env, by):
    if by != env["FABER_OWNER"]:
        raise Invalid(f"o \"pode ir\" é do Owner: --by {env['FABER_OWNER']}")
    c, out = check(root, env)
    if out:
        raise Invalid("\n".join(out))
    envfile = Path(root) / "faber" / "config" / "faber.env"
    paths = [CONTRACT, "faber/config/faber.env"]
    branch = git(root, "rev-parse", "--abbrev-ref", "HEAD")
    antes = envfile.read_bytes()
    try:
        apply_config(envfile, c.get("config") or {})
        if git(root, "status", "--porcelain", "--", *paths):
            if branch in (env["FABER_TRUNK"], env["FABER_MAIN"], "main", "master", "HEAD"):
                raise Invalid(f"há mudança a commitar e a branch é '{branch}': ative numa branch própria (ex.: faber/autonomy)")
            git(root, "add", "--", *paths)
            git(root, "commit", "-q", "-m", "chore(faber): contrato de autonomia aprovado pelo Owner", "--", *paths)
    except Invalid:
        envfile.write_bytes(antes)
        raise
    rec = {"hash": sha(Path(root) / CONTRACT), "at": datetime.now().astimezone().isoformat(timespec="seconds"),
           "by": by, "contract": c}
    dest = record_path(root)
    tmp = dest.with_suffix(".tmp")
    tmp.write_text(json.dumps(rec, ensure_ascii=False, indent=2, default=str) + "\n", encoding="utf-8")
    os.replace(tmp, dest)
    print(summary(c))
    print("OK: modo autônomo LIGADO")
    if branch != env["FABER_TRUNK"]:
        print(f"PENDENTE: leve '{branch}' ao trunk por PR; demanda criada antes desse merge não tem o contrato e não passa no G1")


def status(root):
    rec = record(root)
    if not rec:
        print("AUTONOMY=off")
        return
    try:
        active(root)
        print("AUTONOMY=on")
    except Invalid as exc:
        print("AUTONOMY=invalid")
        print(f"REASON={exc}")
    print(f"SINCE={rec.get('at')} BY={rec.get('by')}")
    print(summary(rec["contract"]))


def main(argv):
    env = {k: os.environ.get(k, "") for k in ("FABER_OWNER", "FABER_TRUNK", "FABER_MAIN", "FABER_BYPASS",
                                              "FABER_INTERACTION", "FABER_GH", "REPO")}
    root, acao = Path(argv[0]), argv[1]
    try:
        if acao == "check":
            c, out = check(root, env)
            if out:
                raise Invalid("\n".join(out))
            print(summary(c))
            print("OK: contrato pronto para o \"pode ir\"")
        elif acao == "start":
            start(root, env, argv[2])
        elif acao == "stop":
            record_path(root).unlink(missing_ok=True)
            print("OK: modo autônomo DESLIGADO")
        else:
            status(root)
        return 0
    except (Invalid, OSError, ValueError, yaml.YAMLError) as exc:
        for linha in str(exc).splitlines():
            print(f"BLOQUEIO: {linha}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
