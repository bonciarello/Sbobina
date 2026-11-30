#!/bin/bash
# Carica nei segreti del repository GitHub il certificato con cui il workflow Release firma l'app.
#
# Serve perché gli aggiornamenti dall'app funzionino: Sbobina installa una nuova versione
# solo se è firmata dallo stesso team della versione già installata. Con la stessa firma
# macOS non chiede di nuovo l'accesso al Portachiavi e alla cartella Documenti.
#
# Uso: ./scripts/setup-release-signing.sh [proprietario/repository]
#
# Sceglie il primo certificato "Developer ID Application" o "Apple Development" del
# Portachiavi (oppure quello indicato in CODESIGN_IDENTITY, come impronta SHA-1), lo esporta
# con una password casuale e imposta MACOS_CERTIFICATE e MACOS_CERTIFICATE_PASSWORD.
# macOS chiede il permesso di esportare la chiave privata: concedilo con la password del Mac.
# Il file .p12 resta solo in una cartella temporanea, cancellata alla fine.
set -euo pipefail
cd "$(dirname "$0")/.."

repo="${1:-bonciarello/Sbobina}"

identities="$(security find-identity -v -p codesigning)"
identity="${CODESIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
  identity="$(echo "$identities" | awk '/Developer ID Application/ { print $2; exit }')"
fi
if [ -z "$identity" ]; then
  identity="$(echo "$identities" | awk '/Apple Development/ { print $2; exit }')"
fi
if [ -z "$identity" ]; then
  echo "Nel Portachiavi non c'è un certificato Developer ID Application o Apple Development." >&2
  echo "Crealo da Xcode › Impostazioni › Account › Gestisci certificati." >&2
  exit 1
fi
name="$(echo "$identities" | awk -v id="$identity" '$2 == id { $1 = ""; $2 = ""; sub(/^  /, ""); print; exit }')"
echo "Certificato: ${name:-$identity}"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
password="$(uuidgen)"

swift -suppress-warnings scripts/export-identity.swift "$identity" "$password" "$workdir/certificate.p12"

base64 -i "$workdir/certificate.p12" | gh secret set MACOS_CERTIFICATE --repo "$repo"
printf '%s' "$password" | gh secret set MACOS_CERTIFICATE_PASSWORD --repo "$repo"

echo "Fatto: le prossime release di $repo saranno firmate con questo certificato."
