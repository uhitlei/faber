#!/bin/bash
# test-ui-slop-check.sh — cada regra pega o que deve e deixa passar o parecido.
set -u
SRC="$(cd "$(dirname "$0")" && pwd)"
SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/faber/scripts/lib" "$SB/faber/config" "$SB/src"
cp "$SRC/ui-slop-check.sh" "$SB/faber/scripts/"; cp "$SRC/lib/config.sh" "$SB/faber/scripts/lib/"
printf 'FABER_REMOTE="origin"\nFABER_TRUNK="main"\n' > "$SB/faber/config/faber.env"
cd "$SB" || exit 1
UI="faber/scripts/ui-slop-check.sh"; PASS=0; FAIL=0
confere() {  # confere <descrição> <rc esperado> <texto esperado> [args do script...]
  local d="$1" rc="$2" txt="$3" out r; shift 3
  out=$(/bin/bash "$UI" "$@" 2>&1); r=$?
  if [ "$r" = "$rc" ] && printf '%s\n' "$out" | grep -qF -- "$txt"; then PASS=$((PASS+1)); echo "ok    $d"
  else FAIL=$((FAIL+1)); echo "FALHA $d (rc=$r, esperado $rc e '$txt')"; printf '%s\n' "$out" | sed 's/^/      /'; fi
}
pega()  { printf '%s\n' "$3" > "src/a.$2"; confere "pega $1: $3" 2 "[$1]" "src/a.$2"; rm -f "src/a.$2"; }
passa() { printf '%s\n' "$2" > "src/a.$1"; confere "passa: $2" 0 "VERDICT=clean" "src/a.$1"; rm -f "src/a.$1"; }

pega gradient-text   tsx '<h1 className="bg-clip-text text-transparent">x</h1>'
pega ai-purple       tsx '<div className="bg-gradient-to-r from-purple-500 to-pink-500">'
pega ai-purple       css '.a { background: linear-gradient(135deg, #667eea, #764ba2); }'
pega stock-palette   css ':root { --bg: #F4F1EA; }'
pega eyebrow         tsx '<p className="text-xs uppercase tracking-widest">Recursos</p>'
pega side-stripe     tsx '<div className="rounded-lg border-l-4 border-primary">'
pega side-stripe     css '.a { border-left: 4px solid var(--x); }'
pega glow            css '.a { box-shadow: 0 0 20px var(--x); }'
pega hard-shadow     css '.a { box-shadow: 4px 4px 0 #000; }'
pega transition-all  tsx '<a className="transition-all">'
pega numbered-marker tsx '<span>01</span>'
pega emoji-icon      vue '<span>🚀</span>'
pega filler          html '<p>Lorem ipsum dolor</p>'
pega focus-removed   tsx '<input className="outline-none" />'
pega focus-removed   tsx '<input className="focus:outline-none" />'
pega focus-removed   css '.a:focus { outline: none; }'
pega zoom-blocked    html '<meta name="viewport" content="width=device-width, user-scalable=no">'

passa tsx '<input className="outline-none focus-visible:ring-2" />'
passa tsx '<input className="focus-visible:ring-2 outline-none" />'
passa tsx '<p className="uppercase">sp</p>'
passa tsx '<a className="border-l border-border transition-colors">'
passa css '.a { box-shadow: 0 0 0 3px var(--ring); }'
passa css '.a { box-shadow: 0 1px 2px var(--shadow); outline: 2px solid var(--ring); }'
passa tsx '<time>10</time>'
passa ts  'const aviso = "🚀 lorem ipsum";'

printf '%s\n' '{/* craft-exception: aspas do cliente, design.md §2 */}' '<b className="border-l-4">' > src/e.tsx
confere "exceção com motivo é listada"        0 "aspas do cliente" src/e.tsx
confere "exceção muda o veredito"             0 "VERDICT=clean-with-exceptions" src/e.tsx
printf '%s\n' '{/* craft-exception: */}' '<b className="border-l-4">' > src/e.tsx
confere "exceção sem motivo não vale"         2 "[side-stripe]" src/e.tsx
confere "arquivo que não existe não é limpo"  3 "VERDICT=not-executed" src/nao-existe.tsx
rm -f src/e.tsx
mkdir -p src/node_modules; echo '<i>01</i>' > src/node_modules/x.html; echo '<i>01</i>' > src/a.test.tsx
confere "pasta: ignora node_modules e testes" 0 "FILES_ANALYSED=0" src

# sem argumentos: só o que mudou contra o trunk, commitado ou não
rm -f src/node_modules/x.html src/a.test.tsx
confere "sem git: não executado"              3 "VERDICT=not-executed"
git init -q -b main .; git config user.email t@t; git config user.name t
echo '<i>01</i>' > src/velho.html; git add -A; git commit -qm base
confere "sem ref do trunk: não executado"     3 "VERDICT=not-executed"
git update-ref refs/remotes/origin/main HEAD
confere "sem mudança: limpo"                  0 "FILES_ANALYSED=0"
echo '<i>02</i>' > "src/tela nova.html"
confere "arquivo novo sem commit, com espaço" 2 "src/tela nova.html:1: [numbered-marker]"
git add -A; git commit -qm novo
confere "arquivo commitado na branch"         2 "SLOP_FINDINGS=1"

echo; echo "RESULTADO: $PASS ok, $FAIL falha(s)."
[ "$FAIL" -eq 0 ]
