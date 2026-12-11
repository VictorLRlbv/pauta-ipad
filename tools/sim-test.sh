#!/usr/bin/env bash
# Instala o app nos simuladores de iPad, roda o autoteste e tira capturas de tela de cada
# arranjo (paisagem, retrato, com e sem prancheta, Split View de 1/2 e 1/3).
# Uso: tools/sim-test.sh <caminho/Pauta.app> <pasta-de-saída>
set -uo pipefail
APP="$1"
OUT="$2"
BUNDLE_ID="io.github.victorlrlbv.pauta"
mkdir -p "$OUT"
FAILED=0

RUNTIME="$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
rs=[r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"]=="iOS"]
rs.sort(key=lambda r:[int(x) for x in r["version"].split(".")])
print(rs[-1]["identifier"])')"
echo "Runtime: $RUNTIME"

pick_device() {  # escolhe, entre os aparelhos aceitos pelo sistema instalado, o mais novo com esse nome
  xcrun simctl list runtimes -j | python3 -c '
import json,sys
want=sys.argv[1].lower(); rt=sys.argv[2]
runtime=[r for r in json.load(sys.stdin)["runtimes"] if r["identifier"]==rt][0]
found=[d for d in runtime.get("supportedDeviceTypes",[]) if want in d["name"].lower()]
print(found[-1]["identifier"] if found else "")' "$1" "$RUNTIME"
}

shoot() {  # udid nome-do-arranjo args...
  local udid="$1" name="$2"; shift 2
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  local container; container="$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data)"
  rm -f "$container/Documents/layout-$name.json"
  xcrun simctl launch "$udid" "$BUNDLE_ID" -openSample -layout "$name" "$@" >/dev/null
  # Espera a partitura abrir (a medição só é gravada com ela na tela), até 60 s.
  for i in $(seq 1 30); do
    [ -f "$container/Documents/layout-$name.json" ] && break
    sleep 2
  done
  sleep 4
  xcrun simctl io "$udid" screenshot "$OUT/$name.png" >/dev/null 2>&1 || echo "sem captura $name"
  cp "$container/Documents/layout-$name.json" "$OUT/" 2>/dev/null || echo "{\"nome\":\"$name\",\"problemas\":[\"sem medição\"]}" > "$OUT/layout-$name.json"
}

run_on() {  # nome-curto padrão-do-tipo
  local short="$1" pattern="$2"
  local type; type="$(pick_device "$pattern")"
  if [ -z "$type" ]; then echo "Sem simulador para '$pattern'"; return 0; fi
  local udid; udid="$(xcrun simctl create "pauta-$short" "$type" "$RUNTIME")"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl install "$udid" "$APP" || { echo "FALHA ao instalar em $short"; FAILED=1; return 0; }

  if [ "$short" = "13" ]; then
    # Autoteste completo (motor, reconhecimento, conversão).
    xcrun simctl launch --console-pty "$udid" "$BUNDLE_ID" -selftest -orientation landscape > "$OUT/selftest-console.log" 2>&1 &
    local pid=$!
    local container; container="$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data)"
    for i in $(seq 1 240); do
      [ -f "$container/Documents/selftest.json" ] && break
      sleep 2
    done
    sleep 6
    cp "$container/Documents/selftest.json" "$OUT/selftest.json" 2>/dev/null \
      || echo '[{"group":"autoteste","name":"terminar","ok":false,"detail":"não terminou (veja selftest-console.log)"}]' > "$OUT/selftest.json"
    xcrun simctl io "$udid" screenshot "$OUT/ipad-13-autoteste.png" >/dev/null 2>&1 || true
    kill "$pid" 2>/dev/null || true
  fi

  shoot "$udid" "ipad-$short-paisagem-prancheta" -orientation landscape -prancheta open
  shoot "$udid" "ipad-$short-paisagem-sem-prancheta" -orientation landscape -prancheta closed
  shoot "$udid" "ipad-$short-retrato-prancheta" -orientation portrait -prancheta open
  shoot "$udid" "ipad-$short-split-metade" -orientation landscape -prancheta open -split 0.5
  shoot "$udid" "ipad-$short-split-terco" -orientation landscape -prancheta open -split 0.33
  xcrun simctl shutdown "$udid" || true
  xcrun simctl delete "$udid" || true
}

run_on 13 "iPad Pro 13-inch"
run_on 11 "iPad Pro 11-inch"
run_on mini "iPad mini"

echo "== Medidas de layout =="
python3 - "$OUT" <<'EOF'
import json,sys,glob,os
for f in sorted(glob.glob(os.path.join(sys.argv[1], "layout-*.json"))):
    d=json.load(open(f))
    p=d.get("problemas",[])
    print(("OK   " if not p else "AVISO"), d.get("nome"), d.get("largura"), "x", d.get("altura"), d.get("arranjo",""), "|", "; ".join(p))
EOF

echo "== Resultado do autoteste =="
python3 - "$OUT/selftest.json" <<'EOF' || FAILED=1
import json,sys
steps=json.load(open(sys.argv[1]))
bad=0
for s in steps:
    print(("OK   " if s["ok"] else "FALHA"), "[%s]" % s.get("group",""), s["name"], "-", s.get("detail",""))
    bad += 0 if s["ok"] else 1
print("%d de %d passos ok" % (len(steps)-bad, len(steps)))
sys.exit(1 if bad or not steps else 0)
EOF
exit $FAILED
