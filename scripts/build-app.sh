#!/bin/bash
# Compila Sbobina e assembla build/Sbobina.app.
#
# Firma: usa CODESIGN_IDENTITY se impostata, altrimenti il primo certificato
# "Apple Development" o "Developer ID" del portachiavi, altrimenti una firma ad hoc.
# Con un certificato vero macOS riconosce l'app anche dopo una ricompilazione,
# quindi non richiede di nuovo i permessi né l'accesso al Portachiavi.
#
# Variabili per le release (le usa .github/workflows/release.yml):
#   APP_VERSION        versione mostrata, per esempio 1.2.0 (predefinita: quella di Info.plist)
#   APP_BUILD          numero di build (predefinito: quello di Info.plist)
#   CODESIGN_HARDENED  1 per firmare con hardened runtime e marca temporale, come richiede
#                      la notarizzazione. In questo modo un errore di firma ferma lo script.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Sbobina.app"

swift build --configuration release --product Sbobina
bin_path="$(swift build --configuration release --show-bin-path)"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$bin_path/Sbobina" "$app/Contents/MacOS/Sbobina"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp -R Resources/it.lproj "$app/Contents/Resources/it.lproj"

plist="$app/Contents/Info.plist"
if [ -n "${APP_VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$plist"
fi
if [ -n "${APP_BUILD:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD" "$plist"
fi

# whisper.cpp è un framework dinamico: va dentro il bundle, e l'eseguibile deve sapere dove cercarlo.
ditto "$bin_path/whisper.framework" "$app/Contents/Frameworks/whisper.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Sbobina"

identity="${CODESIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/Apple Development|Developer ID Application/ { print $2; exit }')"
fi

if [ "${CODESIGN_HARDENED:-0}" = "1" ]; then
  sign_options=(--options runtime --timestamp)
else
  sign_options=(--timestamp=none)
fi

# Prima il framework, poi l'app che lo contiene.
sign() {
  codesign --force "${sign_options[@]}" --sign "$1" "$app/Contents/Frameworks/whisper.framework" \
    && codesign --force "${sign_options[@]}" --sign "$1" "$app"
}

if [ "${CODESIGN_HARDENED:-0}" = "1" ]; then
  [ -n "$identity" ] || { echo "CODESIGN_HARDENED=1 richiede un certificato" >&2; exit 1; }
  sign "$identity"
  echo "Firmata con il certificato $identity (hardened runtime)"
elif [ -n "$identity" ] && sign "$identity" 2>/dev/null; then
  echo "Firmata con il certificato $identity"
else
  sign -
  echo "Firmata ad hoc"
fi

echo "$app"
