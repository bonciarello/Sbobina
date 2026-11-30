// Esporta in .p12 una sola identità di firma (certificato e chiave privata) dal Portachiavi.
// `security export` esporterebbe tutte le identità insieme: qui si sceglie quella giusta
// per impronta SHA-1, la stessa che mostra `security find-identity`.
//
// Uso: swift scripts/export-identity.swift <SHA-1> <password> <file.p12> [portachiavi]
//
// macOS chiede il permesso di esportare la chiave privata: va concesso con la password
// di login del Mac.

import CryptoKit
import Foundation
import Security

let arguments = CommandLine.arguments
guard arguments.count == 4 || arguments.count == 5 else {
    FileHandle.standardError.write(Data("Uso: export-identity.swift <SHA-1> <password> <file.p12> [portachiavi]\n".utf8))
    exit(2)
}
let wanted = arguments[1].uppercased()
let password = arguments[2]
let output = URL(fileURLWithPath: arguments[3])

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

var query: [String: Any] = [
    kSecClass as String: kSecClassIdentity,
    kSecMatchLimit as String: kSecMatchLimitAll,
    kSecReturnRef as String: true,
]
if arguments.count == 5 {
    var keychain: SecKeychain?
    guard SecKeychainOpen(arguments[4], &keychain) == errSecSuccess, let keychain else {
        fail("Portachiavi non trovato: \(arguments[4])")
    }
    query[kSecMatchSearchList as String] = [keychain]
}

var result: CFTypeRef?
guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
      let identities = result as? [SecIdentity]
else { fail("Nessuna identità di firma nel Portachiavi.") }

let identity = identities.first { identity in
    var certificate: SecCertificate?
    guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let certificate else { return false }
    let digest = Insecure.SHA1.hash(data: SecCertificateCopyData(certificate) as Data)
    return digest.map { String(format: "%02X", $0) }.joined() == wanted
}
guard let identity else { fail("Nessuna identità con impronta \(wanted).") }

var parameters = SecItemImportExportKeyParameters(
    version: UInt32(SEC_KEY_IMPORT_EXPORT_PARAMS_VERSION),
    flags: [],
    passphrase: Unmanaged.passUnretained(password as CFString),
    alertTitle: nil,
    alertPrompt: nil,
    accessRef: nil,
    keyUsage: nil,
    keyAttributes: nil
)
var exported: CFData?
let status = SecItemExport(identity, .formatPKCS12, [], &parameters, &exported)
guard status == errSecSuccess, let exported else {
    fail("Esportazione non riuscita: \(SecCopyErrorMessageString(status, nil) as String? ?? "errore \(status)")")
}

do {
    try (exported as Data).write(to: output, options: .withoutOverwriting)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
} catch {
    fail("Impossibile scrivere \(output.path): \(error.localizedDescription)")
}
