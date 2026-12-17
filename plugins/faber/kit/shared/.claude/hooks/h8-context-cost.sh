#!/bin/bash
# H8 — Stop: aviso de conversa cara. Lê o fim do transcrito (últimos ~200 KB,
# nunca o arquivo inteiro), pega o `usage` da última mensagem `assistant` da
# conversa principal (isSidechain falso) e soma input + cache_read +
# cache_creation. Passou de FABER_CONTEXT_WARN_TOKENS (padrão 150000; 0
# desliga): systemMessage sugerindo sessão nova + /faber-resume, no idioma de
# FABER_LANG. Avisa ao cruzar o limite e de novo a cada 50 mil a mais (última
# faixa avisada por session_id em ${TMPDIR:-/tmp}). Nunca bloqueia, nunca
# falha a sessão: qualquer erro = sai 0 calado.
TMP=$(mktemp) || exit 0
trap 'rm -f "$TMP"' EXIT
cat > "$TMP"
python3 - "$TMP" "$(cd "$(dirname "$0")" && pwd)" <<'PYEOF' 2>/dev/null
import json, os, re, sys

CAUDA = 200 * 1024
PASSO = 50000
try:
    sys.path.insert(0, sys.argv[2])
    import faber_config as fc
    data = json.load(open(sys.argv[1]))
    cfg = fc.carregar(data.get("cwd") or os.getcwd())
    limite = int(cfg.get("FABER_CONTEXT_WARN_TOKENS") or 150000)
    sessao = re.sub(r"[^A-Za-z0-9_-]", "", str(data.get("session_id") or ""))
    if not cfg.get("_path") or limite <= 0 or not sessao:
        sys.exit(0)

    with open(data["transcript_path"], "rb") as f:
        f.seek(0, os.SEEK_END)
        ini = max(0, f.tell() - CAUDA)
        f.seek(ini)
        linhas = f.read().decode("utf-8", "replace").splitlines()
    if ini:
        linhas = linhas[1:]          # primeira linha veio cortada
    total = 0
    for linha in reversed(linhas):
        try:
            d = json.loads(linha)
        except ValueError:
            continue
        if d.get("type") != "assistant" or d.get("isSidechain"):
            continue
        u = (d.get("message") or {}).get("usage") or {}
        total = sum(int(u.get(k) or 0) for k in
                    ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
        if total:                    # usage zerado (mensagem sintética): olhar a anterior
            break

    faixa = (total - limite) // PASSO if total > limite else -1
    marca = os.path.join(os.environ.get("TMPDIR") or "/tmp", "faber-h8-" + sessao)
    try:
        avisada = int(open(marca).read().strip())
    except (OSError, ValueError):
        avisada = -1
    if faixa != avisada:
        with open(marca, "w") as f:
            f.write(str(faixa))
    if faixa <= avisada:
        sys.exit(0)

    mil = round(total / 1000)
    if str(cfg.get("FABER_LANG", "")).lower().startswith("en"):
        msg = (f"This conversation is at ~{mil}k tokens. If you will come back after "
               "1 hour, open a new session and run /faber-resume: it costs less.")
    else:
        msg = (f"Esta conversa está com ~{mil} mil tokens. Se for voltar depois de "
               "1 hora, abra uma sessão nova e rode /faber-resume: sai mais barato.")
    print(json.dumps({"systemMessage": msg}))
except Exception:
    pass
sys.exit(0)
PYEOF
exit 0
