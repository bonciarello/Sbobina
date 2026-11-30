import AppKit
import Foundation
import Security

/// Fase dell'installazione di un aggiornamento.
public enum UpdatePhase: Equatable, Sendable {
    /// Frazione scaricata, tra 0 e 1.
    case downloading(Double)
    /// Verifica, estrazione e sostituzione dell'app.
    case installing
}

public protocol UpdateInstalling: Sendable {
    /// Scarica la release, la verifica e prende il posto dell'app attuale sul disco.
    /// Al ritorno la nuova versione è installata: resta solo da riavviare.
    func install(_ release: AppRelease, onPhase: @escaping @Sendable (UpdatePhase) -> Void) async throws
}

/// Installa una release sostituendo il bundle dell'app in esecuzione.
///
/// Prima di toccare l'app attuale controlla che:
/// - l'archivio abbia l'impronta SHA-256 dichiarata nella release;
/// - dentro ci sia un'app con lo stesso identificativo e la versione annunciata;
/// - la firma sia valida e, se l'app attuale è firmata con un certificato,
///   provenga dallo stesso team di sviluppo.
public struct UpdateInstaller: UpdateInstalling {
    let appURL: URL
    let bundleIdentifier: String
    let teamIdentifier: String?
    let configuration: URLSessionConfiguration

    public init(
        appURL: URL,
        bundleIdentifier: String,
        teamIdentifier: String?,
        configuration: URLSessionConfiguration = .default
    ) {
        self.appURL = appURL
        self.bundleIdentifier = bundleIdentifier
        self.teamIdentifier = teamIdentifier
        self.configuration = configuration
    }

    /// L'app in esecuzione, con il team del certificato che l'ha firmata.
    public static func live() -> UpdateInstaller {
        UpdateInstaller(
            appURL: Bundle.main.bundleURL,
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "io.github.bonciarello.Sbobina",
            teamIdentifier: currentTeamIdentifier()
        )
    }

    public func install(_ release: AppRelease, onPhase: @escaping @Sendable (UpdatePhase) -> Void) async throws {
        try checkDestination()

        onPhase(.downloading(0))
        let archive = try await FileDownload.run(
            from: release.archiveURL,
            configuration: configuration,
            expectedBytes: release.archiveSize,
            onProgress: { onPhase(.downloading($0)) }
        )
        defer { try? FileManager.default.removeItem(at: archive) }
        try Task.checkCancellation()

        onPhase(.installing)
        let expected = try await expectedChecksum(for: release)
        let digest = try await Task.detached(priority: .userInitiated) {
            try WhisperModelDownloader.sha256(of: archive)
        }.value
        guard digest == expected else { throw UpdateError.corrupted }

        // Cartella temporanea sullo stesso disco dell'app, così la sostituzione è uno scambio istantaneo.
        let staging = try FileManager.default.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: appURL,
            create: true
        )
        defer { try? FileManager.default.removeItem(at: staging) }

        try await Task.detached(priority: .userInitiated) {
            try Self.extract(archive, into: staging)
        }.value
        let newApp = try Self.findApp(in: staging)
        try validate(newApp, expecting: release.version)
        try Task.checkCancellation()

        _ = try FileManager.default.replaceItemAt(appURL, withItemAt: newApp)
    }

    // MARK: Controlli

    private func checkDestination() throws {
        if appURL.path.contains("/AppTranslocation/") { throw UpdateError.translocated }
        let manager = FileManager.default
        guard appURL.pathExtension == "app",
              manager.isWritableFile(atPath: appURL.path),
              manager.isWritableFile(atPath: appURL.deletingLastPathComponent().path)
        else { throw UpdateError.notWritable }
    }

    private func expectedChecksum(for release: AppRelease) async throws -> String {
        if let sha256 = release.sha256 { return sha256 }
        guard let checksumURL = release.checksumURL else { throw UpdateError.missingChecksum }

        var request = URLRequest(url: checksumURL)
        request.timeoutInterval = 30
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw UpdateError.server(status: status) }
        guard let sha256 = ReleaseFeed.sha256(fromChecksumFile: String(decoding: data, as: UTF8.self)) else {
            throw UpdateError.missingChecksum
        }
        return sha256
    }

    func validate(_ app: URL, expecting version: AppVersion) throws {
        guard let bundle = Bundle(url: app) else { throw UpdateError.invalidArchive }
        guard bundle.bundleIdentifier == bundleIdentifier,
              let shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              AppVersion(shortVersion) == version
        else { throw UpdateError.wrongApp }
        try Self.verifySignature(of: app, requirement: Self.requirement(
            bundleIdentifier: bundleIdentifier,
            teamIdentifier: teamIdentifier
        ))
    }

    /// Regola di firma che la nuova versione deve rispettare.
    /// Un'app firmata ad hoc non ha un team: in quel caso si controlla solo l'identificativo.
    static func requirement(bundleIdentifier: String, teamIdentifier: String?) -> String {
        var requirement = #"identifier "\#(bundleIdentifier)""#
        if let teamIdentifier {
            requirement += #" and anchor apple generic and certificate leaf[subject.OU] = "\#(teamIdentifier)""#
        }
        return requirement
    }

    static func verifySignature(of app: URL, requirement text: String) throws {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError.untrustedSignature
        }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
            throw UpdateError.untrustedSignature
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.untrustedSignature
        }
    }

    /// Team del certificato che ha firmato l'app in esecuzione; `nil` se la firma è ad hoc.
    static func currentTeamIdentifier() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        ) == errSecSuccess else { return nil }
        return (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    // MARK: Archivio

    static func extract(_ archive: URL, into directory: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, directory.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.invalidArchive }
    }

    static func findApp(in directory: URL) throws -> URL {
        let items = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        guard let app = items.first(where: { $0.pathExtension == "app" }) else { throw UpdateError.invalidArchive }
        return app
    }
}

/// Riapre l'app appena l'istanza attuale è uscita.
@MainActor
public enum AppRelauncher {
    public static func relaunch(_ appURL: URL = Bundle.main.bundleURL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Il percorso arriva come argomento ($1), non dentro il comando: niente problemi di virgolette.
        process.arguments = [
            "-c",
            "while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$1\"",
            "sh",
            appURL.path,
        ]
        do {
            try process.run()
        } catch {
            // Senza chi la riapre, meglio lasciarla aperta: la nuova versione partirà al prossimo avvio.
            return
        }
        NSApp.terminate(nil)
    }
}
