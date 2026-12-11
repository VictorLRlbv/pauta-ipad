#!/usr/bin/env bash
# Compila o motor do MuseScore (render core) para iOS.
#
# Uso: engine/build-engine.sh <iphoneos|iphonesimulator>
# Variáveis obrigatórias:
#   QT_IOS_DIR   raiz do Qt para iOS (contém lib/cmake/Qt6/Qt6Config.cmake)
#   QT_HOST_DIR  raiz do Qt para macOS (ferramentas de compilação do Qt)
# Opcionais:
#   ENGINE_BUILD_DIR  pasta de saída (padrão: build/engine-<sdk>)
#   ENGINE_ARCHS      arquiteturas (padrão: arm64 no aparelho, x86_64 no simulador)
#   BUILD_TYPE        Release (padrão) ou Debug
set -euo pipefail

SDK="${1:?informe iphoneos ou iphonesimulator}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MS_TAG="$(tr -d '[:space:]' < "$ROOT/engine/MUSESCORE_VERSION")"
MS_DIR="$ROOT/engine/musescore"
BUILD_TYPE="${BUILD_TYPE:-Release}"
ENGINE_BUILD_DIR="${ENGINE_BUILD_DIR:-$ROOT/build/engine-$SDK}"

case "$SDK" in
  iphoneos)        ENGINE_ARCHS="${ENGINE_ARCHS:-arm64}" ;;
  iphonesimulator) ENGINE_ARCHS="${ENGINE_ARCHS:-x86_64}" ;;
  *) echo "SDK inválido: $SDK" >&2; exit 1 ;;
esac

: "${QT_IOS_DIR:?defina QT_IOS_DIR}"
: "${QT_HOST_DIR:?defina QT_HOST_DIR}"

# 1. Código oficial do MuseScore + ajustes
if [ ! -f "$MS_DIR/.pauta-prepared" ]; then
  rm -rf "$MS_DIR"
  git clone --depth 1 --branch "$MS_TAG" https://github.com/musescore/MuseScore.git "$MS_DIR"
  for p in "$ROOT"/engine/patches/*.patch; do
    echo "Aplicando $(basename "$p")"
    patch -p1 --forward --no-backup-if-mismatch -d "$MS_DIR" < "$p"
  done
  touch "$MS_DIR/.pauta-prepared"
fi

# 2. Camada de renderização (vinda do Aria) dentro da árvore do MuseScore
rm -rf "$MS_DIR/sandbox/engraving"
mkdir -p "$MS_DIR/sandbox"
cp -R "$ROOT/engine/bridge" "$MS_DIR/sandbox/engraving"

# 3. Configurar e compilar
LAUNCHER=()
if command -v ccache >/dev/null 2>&1; then
  LAUNCHER=(-DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache)
fi

cmake -S "$MS_DIR/sandbox/engraving" -B "$ENGINE_BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
  -DCMAKE_OSX_ARCHITECTURES="$ENGINE_ARCHS" \
  -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
  -DCMAKE_PREFIX_PATH="$QT_IOS_DIR;$QT_HOST_DIR" \
  -DQt6_DIR="$QT_IOS_DIR/lib/cmake/Qt6" \
  -DQT_HOST_PATH="$QT_HOST_DIR" \
  -DQT_ADDITIONAL_HOST_PACKAGES_PREFIX_PATH="$QT_HOST_DIR" \
  -DQt6HostInfo_DIR="$QT_HOST_DIR/lib/cmake/Qt6HostInfo" \
  -DQt6CoreTools_DIR="$QT_HOST_DIR/lib/cmake/Qt6CoreTools" \
  -DSCORE_RENDER_QT_TARGET_ROOT="$QT_IOS_DIR" \
  -DSCORE_RENDER_QT_HOST_ROOT="$QT_HOST_DIR" \
  "${LAUNCHER[@]}"

cmake --build "$ENGINE_BUILD_DIR" --target MuseScoreRenderCore

echo "Motor pronto em $ENGINE_BUILD_DIR"
ls -la "$ENGINE_BUILD_DIR" "$ENGINE_BUILD_DIR"/{global,draw,engraving,musicxml}/*.a
