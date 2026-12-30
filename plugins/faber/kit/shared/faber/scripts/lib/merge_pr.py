"""Merge automático no trunk por contrato, e a PR que o desfaz (merge-pr.sh, §24).

Tudo é conferido no commit exato da PR (headRefOid), nunca na cópia de trabalho: é ele
que o --match-head-commit deixa entrar.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
from autonomy import Invalid, active, git, run

E = os.environ.get
SCRIPTS = Path(__file__).resolve().parent.parent
CAMPOS = ("number,url,state,isDraft,baseRefName,headRefOid,isCrossRepository,"
          "mergeable,mergeStateStatus,statusCheckRollup,mergeCommit")
CI = re.compile(r"\.github/workflows/[^/]+\.ya?ml|\.circleci/.+|\.gitlab-ci\.ya?ml|\.travis\.yml"
                r"|azure-pipelines[^/]*\.ya?ml|bitbucket-pipelines\.yml|Jenkinsfile", re.I)
MIGRATION = re.compile(r"(^|/)(migrations|migrate|alembic/versions)/.*\.(sql|py|rb|js|ts|php|go|java|kt|xml)$", re.I)
VOLTA = re.compile(r"rollback|downgrade|\bdown\b|def change", re.I)


class Wait(Exception):
    """Ainda não dá para decidir: rede, ou GitHub/CI sem resposta final."""


def gh(*args):
    rc, out, err = run("gh", *args, timeout=120)
    if rc:
        raise Wait(f"gh {' '.join(args[:2])}: {err or f'exit {rc}'}")
    return out


def prs(branch, state):
    return json.loads(gh("pr", "list", "--repo", E("FABER_REPO"), "--head", branch, "--state", state, "--json", CAMPOS) or "[]")


def fetch(root):
    if run("git", "-C", str(root), "fetch", "-q", E("FABER_REMOTE"), timeout=300)[0]:
        raise Wait(f"git fetch de {E('FABER_REMOTE')} falhou")
    return git(root, "rev-parse", f"refs/remotes/{E('FABER_REMOTE')}/{E('FABER_TRUNK')}")


def changed(root, a, b, *flags):
    out = git(root, "diff", "--name-only", "--no-renames", "-z", *flags, a, b)
    return [p for p in out.split("\0") if p]


def migrations(paths):
    own = (E("FABER_MIGRATIONS_DIR") or "").strip("/")
    return [p for p in paths if MIGRATION.search(p) or (own and p.startswith(own + "/") and Path(p).suffix)]


def ci(root, pr, head, tdir):
    """CI verde no commit da PR; projeto sem CI vale pelos logs pós-integração do mesmo código."""
    checks = pr.get("statusCheckRollup") or []
    if not checks:
        if any(CI.fullmatch(p) for p in git(root, "ls-tree", "-r", "--name-only", head).splitlines()):
            raise Wait("o projeto tem CI, mas nenhuma verificação apareceu na PR ainda "
                       "(se o CI não roda em PR, o merge é do Owner)")
        return local_logs(root, head, tdir)
    ruins, rodando, verdes = [], [], 0
    for c in checks:
        nome = c.get("name") or c.get("context") or "?"
        fim = c.get("conclusion") if "conclusion" in c else c.get("state")
        if c.get("status") not in (None, "COMPLETED") or fim in ("", None, "PENDING", "EXPECTED"):
            rodando.append(nome)
        elif fim not in ("SUCCESS", "NEUTRAL", "SKIPPED"):
            ruins.append(f"{nome} ({fim})")
        verdes += fim == "SUCCESS"
    if ruins:
        return [f"CI vermelho: {', '.join(ruins)}"]
    if rodando:
        raise Wait(f"CI ainda rodando: {', '.join(rodando)}")
    return [] if verdes else ["CI sem nenhuma verificação que tenha passado de fato (só puladas)"]


def code_tree(root, commit):
    """A árvore do commit sem faber/tasks, como o faber_tree do config.sh grava na evidência."""
    with tempfile.TemporaryDirectory() as d:
        env = {**os.environ, "GIT_INDEX_FILE": os.path.join(d, "i")}
        for args in (["read-tree", commit], ["rm", "-r", "-q", "--cached", "--ignore-unmatch", "--", "faber/tasks"], ["write-tree"]):
            r = subprocess.run(["git", "-C", str(root), *args], env=env, capture_output=True, text=True)
            if r.returncode:
                raise Invalid(f"git {args[0]}: {r.stderr.strip()}")
        return r.stdout.strip()


def local_logs(root, head, tdir):
    out, tree = [], code_tree(root, head)
    for nome in ("lint", "build", "test"):
        logs = [p for p in (tdir / "evidence").glob("*.log") if re.fullmatch(rf"\d+-{nome}-post-merge", p.stem)]
        if not logs:
            out.append(f"projeto sem CI e sem evidence/NN-{nome}-post-merge.log")
            continue
        log = max(logs, key=lambda p: int(p.name.split("-")[0]))
        # a primeira ocorrência vale: o corpo do log não troca o cabeçalho do evidence.sh
        cab = dict(re.findall(r"^#\s*([^:\n]+):\s*(\S+)", log.read_text(encoding="utf-8", errors="replace")[:20000], re.M)[::-1])
        if cab.get("exit code") != "0":
            out.append(f"{log.name}: exit code {cab.get('exit code')}")
        elif cab.get("tree") != tree:
            out.append(f"{log.name}: é de outra versão do código; rode de novo depois de integrar o trunk")
    return out


def gates(task, tdir, rec):
    path = tdir / "state.yaml"
    if not path.is_file():
        return [f"faber/tasks/{task}/state.yaml não está no commit da PR"]
    s = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
    out = [] if s.get("state") == "pr-open" else [f"estado '{s.get('state')}', não pr-open (faltou o open-pr.sh?)"]
    g = s.get("gates") or {}
    for k in (f"G{i}" for i in range(1, 8)):
        st = (g.get(k) or {}).get("status")
        if st != "approved" and not (st == "not-applicable" and k not in ("G1", "G6")):
            out.append(f"{k}: {st}")
    g1 = g.get("G1") or {}
    if g1.get("approver") == "contract" and g1.get("contract_hash") != rec["hash"]:
        out.append("G1 é de outro contrato")
    rc, txt, err = run("bash", str(SCRIPTS / "gate-check.sh"), str(tdir), "pr-open", timeout=120)
    if rc:
        out += [l.replace("BLOQUEIO: ", "gate-check: ") for l in txt.splitlines() if l.startswith("BLOQUEIO")] or [f"gate-check: {err}"]
    return out


def verify(root, task, tmp):
    """→ (registro do contrato, PR, trunk). Invalid lista tudo o que recusa; Wait = ainda não dá."""
    trunk_name = E("FABER_TRUNK")
    rec = active(root)
    merge = rec["contract"]["merge"]
    if merge.get("automatic") is not True:
        raise Invalid("o contrato não autoriza merge automático (merge.automatic: true); a PR é do Owner")
    if trunk_name in (E("FABER_MAIN"), "main", "master") or merge.get("into") != trunk_name:
        raise Invalid(f"destino '{trunk_name}': o merge automático só vai ao trunk do contrato, nunca à branch de produção")
    trunk = fetch(root)
    abertas = prs(f"feature/{task}", "open")
    if len(abertas) != 1:
        raise Invalid(f"esperava 1 PR aberta de feature/{task}, achei {len(abertas)}")
    pr = abertas[0]
    if pr["baseRefName"] != trunk_name:
        raise Invalid(f"a base da PR é '{pr['baseRefName']}', não '{trunk_name}'")
    if pr["isCrossRepository"] or pr["isDraft"]:
        raise Invalid("PR de fork ou em rascunho")
    head = pr["headRefOid"]
    if git(root, "rev-parse", f"refs/remotes/{E('FABER_REMOTE')}/feature/{task}") != head:
        raise Wait("a ponta da branch ainda não é a que o GitHub mostra na PR")

    out = []
    if run("git", "-C", str(root), "merge-base", "--is-ancestor", trunk, head)[0]:
        out.append(f"a branch está atrás de {trunk_name}: integre o trunk e refaça o /faber-pr")
    base = git(root, "merge-base", trunk, head)
    mudou = changed(root, base, head)
    fora = [p for p in mudou if p.lower().startswith((".github/", ".claude/", "faber/")) and not p.startswith(f"faber/tasks/{task}/")]
    if fora:
        out.append(f"o diff toca pipeline ou a própria fábrica, e isso é do Owner: {', '.join(fora[:5])}")
    novas = migrations(changed(root, base, head, "--diff-filter=AM"))
    # ponytail: basta o arquivo falar da volta (ou ter o par .down); se ela presta é revisão do db-guardian
    for p in novas:
        corpo = git(root, "show", f"{head}:{p}")
        par = any("down" in Path(o).name.lower() and Path(o).parent == Path(p).parent for o in novas)
        if corpo.strip() and not par and not VOLTA.search(corpo):
            out.append(f"migration sem plano de rollback: {p}")

    pacote = subprocess.run(["git", "-C", str(root), "archive", head, f"faber/tasks/{task}"], capture_output=True)
    if pacote.returncode:
        raise Invalid("\n".join(out + [f"a PR não traz faber/tasks/{task}"]))
    subprocess.run(["tar", "-x", "-C", tmp], input=pacote.stdout, check=True)
    tdir = Path(tmp) / "faber" / "tasks" / task
    out += gates(task, tdir, rec)
    if pr["mergeable"] == "CONFLICTING":
        out.append("a PR tem conflito")
    espera = None
    try:
        out += ci(root, pr, head, tdir)
    except Wait as exc:
        espera = exc
    if out:         # recusa certa vem antes da espera
        raise Invalid("\n".join(out))
    if espera:
        raise espera
    if pr["mergeable"] != "MERGEABLE":
        raise Wait("o GitHub ainda está calculando se a PR pode ser mergeada")
    if pr["mergeStateStatus"] == "BLOCKED":
        raise Invalid(f"a proteção de {trunk_name} no GitHub barra o merge (revisão ou verificação exigida)")
    return rec, pr, trunk


def mark(root, task, commit):
    """A tag de retorno aponta para o trunk imediatamente antes do merge."""
    tag, remote = f"refs/tags/faber/before-{task}", E("FABER_REMOTE")
    atual = run("git", "-C", str(root), "ls-remote", remote, tag)[1].split("\t")[0]
    if atual != commit:
        # --force só alcança esta tag: sobra de uma tentativa que não chegou ao merge
        git(root, "push", "-q", "--force", remote, f"{commit}:{tag}")
    git(root, "update-ref", tag, commit)


def merged(task):
    """A PR mergeada da demanda no trunk, com merge commit; None se não há."""
    ok = [p for p in prs(f"feature/{task}", "merged") if p["baseRefName"] == E("FABER_TRUNK")
          and not p["isCrossRepository"] and p.get("mergeCommit")]
    return max(ok, key=lambda p: p["number"]) if ok else None


def close(root, task, pr):
    """Depois do merge: tag conferida no pai do merge commit, e o fechamento de sempre."""
    fetch(root)
    oid = pr["mergeCommit"]["oid"]
    mark(root, task, git(root, "rev-parse", f"{oid}^1"))
    print(f"MERGED={oid}\nMARKER=faber/before-{task}", flush=True)
    rc = subprocess.run(["bash", str(SCRIPTS / "close-task.sh"), task]).returncode
    if rc:
        print(f"PENDENTE: {task} está mergeada, mas o fechamento saiu com {rc} — reexecute merge-pr.sh {task}")
    return 4 if rc else 0


def merge(root, task):
    aberta = prs(f"feature/{task}", "open")
    feita = None if aberta else merged(task)
    if feita:       # reexecução: o merge já aconteceu, falta fechar
        fetch(root)
        if "Faber-Contract:" not in git(root, "log", "-1", "--format=%B", feita["mergeCommit"]["oid"]):
            raise Invalid(f"a PR de {task} já foi mergeada pelo Owner: feche com close-task.sh {task}")
        return close(root, task, feita)
    with tempfile.TemporaryDirectory() as tmp:
        rec, pr, trunk = verify(root, task, tmp)
    mark(root, task, trunk)
    # sem --admin; o registro diz que foi o contrato, porque o login do gh é o da pessoa
    gh("pr", "merge", str(pr["number"]), "--repo", E("FABER_REPO"), "--merge", "--match-head-commit", pr["headRefOid"],
       "--body", f"Merge automático pelo contrato de autonomia.\n\nFaber-Contract: {rec['hash']}")
    feita = merged(task)
    if not feita:
        raise Wait("o GitHub aceitou o pedido, mas a PR ainda não consta como mergeada")
    try:
        return close(root, task, feita)
    except (Invalid, Wait) as exc:
        print(f"PENDENTE: {task} está mergeada, falta fechar ({exc}) — reexecute merge-pr.sh {task}")
        return 4


def undo(root, task, motivo):
    trunk, branch, remote = fetch(root), f"revert/{task}", E("FABER_REMOTE")
    ja = prs(branch, "open")
    if ja:
        print(f"PR={ja[0]['url']}")
        return 0
    pr = merged(task)
    if not pr:
        raise Invalid(f"não há PR de {task} mergeada em {E('FABER_TRUNK')}")
    oid = pr["mergeCommit"]["oid"]
    if len(git(root, "rev-list", "--parents", "-1", oid).split()) != 3:
        raise Invalid(f"{oid[:12]} não é um merge commit (squash ou rebase?): desfaça à mão")
    if run("git", "-C", str(root), "merge-base", "--is-ancestor", oid, trunk)[0]:
        raise Invalid(f"{oid[:12]} não está em {E('FABER_TRUNK')}")
    if not run("git", "-C", str(root), "ls-remote", "--heads", remote, f"refs/heads/{branch}")[1].strip():
        with tempfile.TemporaryDirectory() as tmp:
            wt = os.path.join(tmp, "wt")
            git(root, "worktree", "add", "-q", "--detach", wt, trunk)
            try:
                rc, _, err = run("git", "-C", wt, "revert", "--no-commit", "-m", "1", oid)
                if rc:
                    raise Invalid(f"o revert conflita com o que entrou depois; é uma demanda de correção (/faber-bug)\n{err}")
                # o registro da demanda (gates, evidência) fica: só o código volta
                git(wt, "checkout", trunk, "--", f"faber/tasks/{task}")
                if not git(wt, "status", "--porcelain"):
                    raise Invalid(f"nada a desfazer: o código de {task} já não está em {E('FABER_TRUNK')}")
                git(wt, "commit", "-q", "-m", f"revert({task}): desfaz o merge {oid[:12]}\n\n{motivo}")
                git(wt, "push", "-q", remote, f"HEAD:refs/heads/{branch}")
            finally:
                run("git", "-C", str(root), "worktree", "remove", "--force", wt)
    corpo = f"Desfaz só {task} (merge {oid}, PR {pr['url']}).\n\n**Motivo:** {motivo}\n\nO registro em `faber/tasks/{task}/` fica."
    banco = migrations(changed(root, f"{oid}^1", oid))
    if banco:
        aviso = f"o revert não desfaz o banco; aplique o rollback de: {', '.join(banco)}"
        print(f"AVISO: {aviso}")
        corpo += f"\n\n**Atenção:** {aviso}"
    url = gh("pr", "create", "--repo", E("FABER_REPO"), "--base", E("FABER_TRUNK"), "--head", branch,
             "--title", f"revert({task}): desfaz a demanda", "--body", corpo).strip().splitlines()[-1]
    print(f"PR={url}\n→ {E('FABER_OWNER_NAME')}: o merge desta PR é seu. Para trazer {task} de volta depois, reverta este revert.")
    return 0


def main(argv):
    root, acao, task = Path(argv[0]).resolve(), argv[1], argv[2]
    try:
        if acao == "undo":
            return undo(root, task, argv[3])
        wt = (root / git(root, "rev-parse", "--git-common-dir")).resolve().parent / ".claude" / "worktrees" / task
        aqui = Path.cwd().resolve()
        if wt in (root, aqui, *aqui.parents):
            raise Invalid("rode da raiz: o worktree da demanda é removido no fechamento")
        if acao == "merge":
            return merge(root, task)
        with tempfile.TemporaryDirectory() as tmp:
            pr = verify(root, task, tmp)[1]
        print(f"OK: {pr['url']} pode ser mergeada em {E('FABER_TRUNK')}")
        return 0
    except Wait as exc:
        print(f"AGUARDE: {exc} — reexecute")
        return 3
    except (Invalid, OSError, ValueError, KeyError, yaml.YAMLError, subprocess.CalledProcessError) as exc:
        for linha in str(exc).splitlines():
            print(f"BLOQUEIO: {linha}")
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
