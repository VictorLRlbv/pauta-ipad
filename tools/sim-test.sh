#!/usr/bin/env bash
# Instala o app no simulador de iPad, roda o autoteste e tira capturas de tela.
# Uso: tools/sim-test.sh <caminho/Pauta.app> <pasta-de-saída>
set -euo pipefail
APP="$1"
OUT="$2"
BUNDLE_ID="io.github.victorlrlbv.pauta"
mkdir -p "$OUT"

RUNTIME="$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
rs=[r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"]=="iOS"]
rs.sort(key=lambda r:[int(x) for x in r["version"].split(".")])
print(rs[-1]["identifier"])')"
echo "Runtime: $RUNTIME"

pick_device() {  # escolhe o primeiro tipo de aparelho disponível que contém o texto
  xcrun simctl list devicetypes -j | python3 -c '
import json,sys
want=sys.argv[1].lower()
for d in json.load(sys.stdin)["devicetypes"]:
    if want in d["name"].lower():
        print(d["identifier"]); break' "$1"
}

run_on() {  # nome-curto padrão-do-tipo
  local short="$1" pattern="$2"
  local type; type="$(pick_device "$pattern")"
  if [ -z "$type" ]; then echo "Sem simulador para '$pattern'"; return 0; fi
  local udid; udid="$(xcrun simctl create "pauta-$short" "$type" "$RUNTIME")"
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl install "$udid" "$APP"

  if [ "$short" = "13" ]; then
    # Autoteste: abrir, editar, desfazer/refazer, salvar, reabrir, gerar som
    xcrun simctl launch --console-pty "$udid" "$BUNDLE_ID" -selftest > "$OUT/selftest-console.log" 2>&1 &
    local pid=$!
    local container; container="$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data)"
    for i in $(seq 1 180); do
      [ -f "$container/Documents/selftest.json" ] && break
      sleep 2
    done
    sleep 8
    cp "$container/Documents/selftest.json" "$OUT/selftest.json" 2>/dev/null || echo '[{"name":"autoteste","ok":false,"detail":"não terminou"}]' > "$OUT/selftest.json"
    xcrun simctl io "$udid" screenshot "$OUT/ipad-$short-selftest.png" || true
    kill "$pid" 2>/dev/null || true
    xcrun simctl terminate "$udid" "$BUNDLE_ID" || true
  fi

  xcrun simctl launch "$udid" "$BUNDLE_ID" -openSample
  sleep 25
  xcrun simctl io "$udid" screenshot "$OUT/ipad-$short.png" || true
  xcrun simctl shutdown "$udid" || true
  xcrun simctl delete "$udid" || true
}

run_on 13 "iPad Pro 13-inch"
run_on 11 "iPad Pro 11-inch"
run_on mini "iPad mini"

echo "Resultado do autoteste:"
python3 - "$OUT/selftest.json" <<'EOF'
import json,sys
steps=json.load(open(sys.argv[1]))
bad=0
for s in steps:
    print(("OK   " if s["ok"] else "FALHA"), s["name"], s.get("detail",""))
    bad += 0 if s["ok"] else 1
sys.exit(1 if bad or not steps else 0)
EOF
