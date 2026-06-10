#!/bin/bash
#
#  build.sh — Compila Permanent Eraser como app nativa Apple Silicon (arm64)
#  y la empaqueta en un .app firmado ad-hoc.
#
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Permanent Eraser"
APP="build/${APP_NAME}.app"
EXEC="PermanentEraser"

echo "›  Limpiando build anterior…"
rm -rf build
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"

echo "›  Compilando (arm64, optimizado)…"
swiftc \
    -O -wmo \
    -swift-version 5 \
    -target arm64-apple-macos13.0 \
    -framework AppKit -framework Foundation \
    Sources/*.swift \
    -o "${APP}/Contents/MacOS/${EXEC}"

echo "›  Copiando recursos…"
cp Info.plist "${APP}/Contents/Info.plist"
cp Resources/PermanentEraser.icns "${APP}/Contents/Resources/"
cp Resources/Shredder.aiff "${APP}/Contents/Resources/"
cp -R Resources/es.lproj "${APP}/Contents/Resources/"
printf 'APPL????' > "${APP}/Contents/PkgInfo"

echo "›  Firmando (ad-hoc)…"
codesign --force --deep --sign - "${APP}"

echo "✓  Listo: ${APP}"
echo "   Arquitectura: $(lipo -archs "${APP}/Contents/MacOS/${EXEC}")"
