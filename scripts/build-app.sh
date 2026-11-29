#!/bin/bash
# Compila Sbobina e assembla build/Sbobina.app.
#
# Firma: usa CODESIGN_IDENTITY se impostata, altrimenti il primo certificato
# "Apple Development" o "Developer ID" del portachiavi, altrimenti una firma ad hoc.
# Con un certificato vero macOS riconosce l'app anche dopo una ricompilazione,
# quindi non richiede di nuovo i permessi né l'accesso al Portachiavi.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Sbobina.app"

swift build --configuration release --product Sbobina
binary="$(swift build --configuration release --show-bin-path)/Sbobina"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Sbobina"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R Resources/it.lproj "$app/Contents/Resources/it.lproj"

identity="${CODESIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/Apple Development|Developer ID Application/ { print $2; exit }')"
fi

if [ -n "$identity" ] && codesign --force --timestamp=none --sign "$identity" "$app" 2>/dev/null; then
  echo "Firmata con il certificato $identity"
else
  codesign --force --sign - "$app"
  echo "Firmata ad hoc"
fi

echo "$app"
