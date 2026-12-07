#!/bin/bash
# Compila Recorte.app (arm64 nativo) sin Xcode, solo con Command Line Tools.
# Uso: ./build.sh            -> build/Recorte.app
#      ./build.sh install    -> además la copia a /Applications
# Firma: usa la identidad en $SIGN_ID si existe; si no, firma ad-hoc.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Recorte.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
  -target arm64-apple-macos14.0 \
  -framework AppKit -framework ScreenCaptureKit -framework Carbon -framework SwiftUI -framework ServiceManagement \
  Sources/*.swift -o "$APP/Contents/MacOS/Recorte"

cp Info.plist "$APP/Contents/Info.plist"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/"

# Por defecto firma con el certificado local "Recorte Dev" (mantiene el permiso de pantalla entre compilaciones).
if [ -z "${SIGN_ID:-}" ] && security find-identity -p codesigning | grep -q '"Recorte Dev"'; then
  SIGN_ID="Recorte Dev"
fi
codesign --force --options runtime --sign "${SIGN_ID:--}" --identifier local.recorte.app "$APP"
echo "OK -> $APP ($(lipo -archs "$APP/Contents/MacOS/Recorte"))"

if [ "${1:-}" = "install" ]; then
  pkill -x Recorte 2>/dev/null || true
  rm -rf /Applications/Recorte.app
  cp -R "$APP" /Applications/
  echo "Instalada en /Applications/Recorte.app"
fi
