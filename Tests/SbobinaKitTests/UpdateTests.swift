import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import SbobinaKit

@Suite("Numeri di versione")
struct AppVersionTests {
    @Test("Legge i tag delle release e ignora le versioni di prova")
    func parsing() {
        #expect(AppVersion("v1.2.3")?.components == [1, 2, 3])
        #expect(AppVersion("1.10")?.components == [1, 10])
        #expect(AppVersion("1.2.0-beta") == nil)
        #expect(AppVersion("") == nil)
        #expect(AppVersion("v") == nil)
        #expect(AppVersion("1..2") == nil)
    }

    @Test("Confronta le versioni numero per numero")
    func comparison() throws {
        let v = { (text: String) in AppVersion(text)! }
        #expect(v("1.2.0") > v("1.1.9"))
        #expect(v("1.10.0") > v("1.9.9"))
        #expect(v("2.0") > v("1.99.99"))
        #expect(v("1.2") == v("1.2.0"))
        #expect(!(v("1.2.0") > v("1.2")))
        #expect(v("v1.2.0").description == "1.2.0")
    }
}

@Suite("Release su GitHub")
struct ReleaseFeedTests {
    @Test("Legge archivio e impronta dalla risposta di GitHub")
    func decodesRelease() async throws {
        let server = StubProtocol.server { request in
            #expect(request.url?.path() == "/repos/bonciarello/Sbobina/releases/latest")
            #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
            return (200, UpdateFixtures.latestRelease)
        }
        let release = try #require(
            try await ReleaseFeed(baseURL: server.baseURL, session: server.session).latest()
        )
        #expect(release.version == AppVersion("1.1.0"))
        #expect(release.archiveURL.lastPathComponent == "Sbobina-1.1.0.zip")
        #expect(release.archiveSize == 4_316_021)
        #expect(release.sha256 == "85c64b38e265e9704f775988185e118ecf46ad5716cef483988570e834b81b64")
        #expect(release.checksumURL?.lastPathComponent == "Sbobina-1.1.0.zip.sha256")
        #expect(release.pageURL.absoluteString == "https://github.com/bonciarello/Sbobina/releases/tag/v1.1.0")
    }

    @Test("Senza release pubblicate non c'è niente da proporre")
    func noRelease() async throws {
        let server = StubProtocol.server { _ in (404, #"{"message":"Not Found"}"#) }
        let release = try await ReleaseFeed(baseURL: server.baseURL, session: server.session).latest()
        #expect(release == nil)
    }

    @Test("Una release senza archivio dell'app viene ignorata")
    func releaseWithoutArchive() throws {
        let json = #"""
        {"tag_name":"v2.0.0","html_url":"https://github.com/x/y/releases/tag/v2.0.0",
         "draft":false,"prerelease":false,"assets":[]}
        """#
        #expect(try ReleaseFeed.release(from: Data(json.utf8)) == nil)
    }

    @Test("Le versioni di prova non vengono proposte")
    func prerelease() throws {
        let json = UpdateFixtures.latestRelease.replacingOccurrences(of: #""prerelease": false"#, with: #""prerelease": true"#)
        #expect(try ReleaseFeed.release(from: Data(json.utf8)) == nil)
    }

    @Test("Il limite di richieste di GitHub ha un messaggio suo")
    func rateLimited() async throws {
        let server = StubProtocol.server { _ in (429, #"{"message":"rate limit"}"#) }
        await #expect(throws: UpdateError.rateLimited) {
            try await ReleaseFeed(baseURL: server.baseURL, session: server.session).latest()
        }
    }

    @Test("Legge le impronte nei due formati")
    func checksums() {
        let hex = String(repeating: "ab", count: 32)
        #expect(ReleaseFeed.sha256(fromDigest: "sha256:\(hex.uppercased())") == hex)
        #expect(ReleaseFeed.sha256(fromDigest: "md5:\(hex)") == nil)
        #expect(ReleaseFeed.sha256(fromChecksumFile: "\(hex)  Sbobina-1.2.0.zip\n") == hex)
        #expect(ReleaseFeed.sha256(fromChecksumFile: "non è un'impronta") == nil)
    }
}

@Suite("Installazione degli aggiornamenti")
struct UpdateInstallerTests {
    static let bundleIdentifier = "io.github.bonciarello.Sbobina.test"

    /// Cartella con l'app "installata" e l'archivio della nuova versione servito da un finto GitHub.
    struct Setup {
        let root: URL
        let installedApp: URL
        let archive: Data
        let baseURL: URL
        let configuration: URLSessionConfiguration

        func release(sha256: String? = nil, version: String = "1.2.0", checksumURL: URL? = nil) -> AppRelease {
            AppRelease(
                version: AppVersion(version)!,
                pageURL: baseURL,
                archiveURL: baseURL.appending(path: "Sbobina.zip"),
                archiveSize: Int64(archive.count),
                sha256: sha256 ?? UpdateFixtures.sha256(archive),
                checksumURL: checksumURL
            )
        }

        func installer(teamIdentifier: String? = nil) -> UpdateInstaller {
            UpdateInstaller(
                appURL: installedApp,
                bundleIdentifier: UpdateInstallerTests.bundleIdentifier,
                teamIdentifier: teamIdentifier,
                configuration: configuration
            )
        }

        var installedVersion: String? {
            Bundle(url: installedApp).flatMap { _ in
                NSDictionary(contentsOf: installedApp.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String
            }
        }
    }

    func makeSetup(
        newVersion: String = "1.2.0",
        newIdentifier: String = UpdateInstallerTests.bundleIdentifier,
        signed: Bool = true
    ) throws -> Setup {
        let root = try Fixtures.temporaryDirectory()
        let applications = root.appending(path: "Applications", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        let installed = try UpdateFixtures.makeApp(
            at: applications, identifier: Self.bundleIdentifier, version: "1.1.0", signed: true
        )

        let build = root.appending(path: "build", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: build, withIntermediateDirectories: true)
        let newApp = try UpdateFixtures.makeApp(at: build, identifier: newIdentifier, version: newVersion, signed: signed)
        let zip = root.appending(path: "Sbobina.zip")
        try UpdateFixtures.run("/usr/bin/ditto", "-c", "-k", "--keepParent", newApp.path, zip.path)
        let archive = try Data(contentsOf: zip)

        let server = StubProtocol.dataServer { request in
            switch request.url?.lastPathComponent {
            case "Sbobina.zip": (200, archive)
            case "Sbobina.zip.sha256": (200, Data("\(UpdateFixtures.sha256(archive))  Sbobina.zip\n".utf8))
            default: (404, Data())
            }
        }
        return Setup(
            root: root, installedApp: installed, archive: archive,
            baseURL: server.baseURL, configuration: server.configuration
        )
    }

    @Test("Scarica, verifica e sostituisce l'app")
    func installs() async throws {
        let setup = try makeSetup()
        let phases = Mutex<[UpdatePhase]>([])
        try await setup.installer().install(setup.release()) { phase in
            phases.withLock { $0.append(phase) }
        }
        #expect(setup.installedVersion == "1.2.0")
        #expect(phases.withLock { $0.first } == .downloading(0))
        #expect(phases.withLock { $0.last } == .installing)
    }

    @Test("Senza impronta nella risposta usa il file .sha256")
    func checksumFile() async throws {
        let setup = try makeSetup()
        var release = setup.release()
        release = AppRelease(
            version: release.version, pageURL: release.pageURL, archiveURL: release.archiveURL,
            archiveSize: release.archiveSize, sha256: nil,
            checksumURL: setup.baseURL.appending(path: "Sbobina.zip.sha256")
        )
        try await setup.installer().install(release) { _ in }
        #expect(setup.installedVersion == "1.2.0")
    }

    @Test("Un archivio con l'impronta sbagliata non tocca l'app")
    func wrongChecksum() async throws {
        let setup = try makeSetup()
        await #expect(throws: UpdateError.corrupted) {
            try await setup.installer().install(setup.release(sha256: String(repeating: "0", count: 64))) { _ in }
        }
        #expect(setup.installedVersion == "1.1.0")
    }

    @Test("Un'app con un altro identificativo o un'altra versione viene rifiutata")
    func wrongApp() async throws {
        let other = try makeSetup(newIdentifier: "com.example.Altro")
        await #expect(throws: UpdateError.wrongApp) {
            try await other.installer().install(other.release()) { _ in }
        }
        #expect(other.installedVersion == "1.1.0")

        let mismatch = try makeSetup(newVersion: "1.3.0")
        await #expect(throws: UpdateError.wrongApp) {
            try await mismatch.installer().install(mismatch.release(version: "1.2.0")) { _ in }
        }
        #expect(mismatch.installedVersion == "1.1.0")
    }

    @Test("Un'app senza firma, o firmata da un altro team, viene rifiutata")
    func untrusted() async throws {
        let unsigned = try makeSetup(signed: false)
        await #expect(throws: UpdateError.untrustedSignature) {
            try await unsigned.installer().install(unsigned.release()) { _ in }
        }
        #expect(unsigned.installedVersion == "1.1.0")

        // L'app di prova è firmata ad hoc: non può venire dal team dell'app installata.
        let adHoc = try makeSetup()
        await #expect(throws: UpdateError.untrustedSignature) {
            try await adHoc.installer(teamIdentifier: "ABCDE12345").install(adHoc.release()) { _ in }
        }
        #expect(adHoc.installedVersion == "1.1.0")
    }

    @Test("La regola di firma chiede lo stesso team quando c'è")
    func requirement() {
        #expect(UpdateInstaller.requirement(bundleIdentifier: "a.b", teamIdentifier: nil) == #"identifier "a.b""#)
        #expect(
            UpdateInstaller.requirement(bundleIdentifier: "a.b", teamIdentifier: "ABCDE12345")
                == #"identifier "a.b" and anchor apple generic and certificate leaf[subject.OU] = "ABCDE12345""#
        )
    }
}

@MainActor
@Suite("Aggiornamenti nel popover")
struct UpdaterTests {
    final class FakeInstaller: UpdateInstalling {
        let outcome: Mutex<Result<Void, UpdateError>>
        let calls = Mutex(0)
        /// Se impostato, l'installazione resta ferma finché il test non la annulla.
        let waitsForCancellation: Bool

        init(outcome: Result<Void, UpdateError> = .success(()), waitsForCancellation: Bool = false) {
            self.outcome = Mutex(outcome)
            self.waitsForCancellation = waitsForCancellation
        }

        func install(_ release: AppRelease, onPhase: @escaping @Sendable (UpdatePhase) -> Void) async throws {
            calls.withLock { $0 += 1 }
            onPhase(.downloading(0.5))
            if waitsForCancellation {
                try await Task.sleep(for: .seconds(30))
            }
            try outcome.withLock { $0 }.get()
        }
    }

    final class Feed: Sendable {
        let result: Mutex<Result<AppRelease?, UpdateError>>
        let calls = Mutex(0)

        init(_ result: Result<AppRelease?, UpdateError>) {
            self.result = Mutex(result)
        }

        func fetch() throws -> AppRelease? {
            calls.withLock { $0 += 1 }
            return try result.withLock { $0 }.get()
        }
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    struct Environment {
        let updater: Updater
        let feed: Feed
        let installer: FakeInstaller
        let clock: Clock
        let relaunches: () -> Int
    }

    func makeEnvironment(
        current: String = "1.1.0",
        latest: Result<AppRelease?, UpdateError> = .success(UpdateFixtures.release("1.2.0")),
        installer: FakeInstaller = FakeInstaller()
    ) -> Environment {
        let feed = Feed(latest)
        let clock = Clock()
        var relaunches = 0
        let counter = { relaunches }
        let updater = Updater(
            currentVersion: AppVersion(current),
            fetchLatest: { try feed.fetch() },
            installer: installer,
            relaunch: { relaunches += 1 },
            now: { clock.now }
        )
        return Environment(updater: updater, feed: feed, installer: installer, clock: clock, relaunches: counter)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Una versione più recente compare nel popover")
    func newerVersion() async {
        let env = makeEnvironment()
        await env.updater.check(userInitiated: false)
        #expect(env.updater.available?.version == AppVersion("1.2.0"))
        #expect(env.updater.lastOutcome == nil)
    }

    @Test("La stessa versione o una più vecchia non viene proposta")
    func sameVersion() async {
        for latest in ["1.1.0", "1.0.9"] {
            let env = makeEnvironment(latest: .success(UpdateFixtures.release(latest)))
            await env.updater.check(userInitiated: false)
            #expect(env.updater.available == nil)
            #expect(env.updater.lastOutcome == .upToDate(env.clock.now))
        }
    }

    @Test("Senza numero di versione non si controlla niente")
    func noCurrentVersion() async {
        let env = makeEnvironment(current: "sviluppo")
        await env.updater.check(userInitiated: true)
        #expect(env.feed.calls.withLock { $0 } == 0)
        #expect(env.updater.available == nil)
    }

    @Test("Gli errori dei controlli automatici restano nascosti, quelli chiesti no")
    func errors() async {
        let env = makeEnvironment(latest: .failure(.server(status: 502)))
        await env.updater.check(userInitiated: false)
        #expect(env.updater.lastOutcome == nil)

        await env.updater.check(userInitiated: true)
        #expect(env.updater.lastOutcome == .failed(UpdateError.server(status: 502).localizedDescription))
    }

    @Test("All'apertura del popover controlla al massimo una volta l'ora")
    func staleCheck() async {
        let env = makeEnvironment()
        let calls = { env.feed.calls.withLock { $0 } }

        env.updater.checkIfStale()
        await waitUntil { calls() == 1 && !env.updater.isChecking }
        env.clock.now += 30 * 60
        env.updater.checkIfStale()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(calls() == 1)

        env.clock.now += 31 * 60
        env.updater.checkIfStale()
        await waitUntil { calls() == 2 }
        #expect(calls() == 2)
    }

    @Test("Installare scarica la nuova versione e riavvia l'app")
    func install() async {
        let env = makeEnvironment()
        await env.updater.check(userInitiated: false)
        env.updater.install()
        #expect(env.updater.phase == .downloading(0))

        await waitUntil { env.relaunches() == 1 }
        #expect(env.relaunches() == 1)
        #expect(env.updater.phase == .installing)
        #expect(env.updater.installIssue == nil)
    }

    @Test("Un'installazione fallita lascia il messaggio e permette di riprovare")
    func installFailure() async {
        let env = makeEnvironment(installer: FakeInstaller(outcome: .failure(.untrustedSignature)))
        await env.updater.check(userInitiated: false)
        env.updater.install()

        await waitUntil { env.updater.installIssue != nil }
        #expect(env.updater.phase == nil)
        #expect(env.updater.installIssue == UpdateError.untrustedSignature.localizedDescription)
        #expect(env.relaunches() == 0)
        #expect(env.updater.available != nil)
    }

    @Test("Annullare il download torna allo stato iniziale senza errori")
    func cancel() async {
        let env = makeEnvironment(installer: FakeInstaller(waitsForCancellation: true))
        await env.updater.check(userInitiated: false)
        env.updater.install()
        await waitUntil { env.updater.phase == .downloading(0.5) }
        #expect(env.updater.phase == .downloading(0.5))

        env.updater.cancelInstall()
        await waitUntil { env.updater.phase == nil }
        #expect(env.updater.phase == nil)
        #expect(env.updater.installIssue == nil)
        #expect(env.relaunches() == 0)
    }
}

enum UpdateFixtures {
    /// Risposta vera di GitHub per la release 1.1.0, ridotta ai campi che servono.
    static let latestRelease = #"""
    {
     "html_url": "https://github.com/bonciarello/Sbobina/releases/tag/v1.1.0",
     "tag_name": "v1.1.0",
     "name": "Sbobina 1.1.0",
     "draft": false,
     "prerelease": false,
     "published_at": "2026-11-29T18:51:38Z",
     "assets": [
      {
       "name": "Sbobina-1.1.0.zip",
       "size": 4316021,
       "content_type": "application/zip",
       "browser_download_url": "https://github.com/bonciarello/Sbobina/releases/download/v1.1.0/Sbobina-1.1.0.zip",
       "digest": "sha256:85c64b38e265e9704f775988185e118ecf46ad5716cef483988570e834b81b64"
      },
      {
       "name": "Sbobina-1.1.0.zip.sha256",
       "size": 84,
       "content_type": "application/octet-stream",
       "browser_download_url": "https://github.com/bonciarello/Sbobina/releases/download/v1.1.0/Sbobina-1.1.0.zip.sha256",
       "digest": "sha256:36cf3089a5d308a713913fac9506de2c4e1b006cc6fe0c6e391faaa6f4155c23"
      }
     ]
    }
    """#

    static func release(_ version: String) -> AppRelease {
        let base = URL(string: "https://github.com/bonciarello/Sbobina/releases")!
        return AppRelease(
            version: AppVersion(version)!,
            pageURL: base.appending(path: "tag/v\(version)"),
            archiveURL: base.appending(path: "download/v\(version)/Sbobina-\(version).zip"),
            archiveSize: 1000,
            sha256: String(repeating: "0", count: 64),
            checksumURL: nil
        )
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Un'app minima: Info.plist e un eseguibile che è uno script, firmata ad hoc se richiesto.
    static func makeApp(at directory: URL, identifier: String, version: String, signed: Bool) throws -> URL {
        let app = directory.appending(path: "Sbobina.app", directoryHint: .isDirectory)
        let macOS = app.appending(path: "Contents/MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)

        let info: [String: Any] = [
            "CFBundleIdentifier": identifier,
            "CFBundleShortVersionString": version,
            "CFBundleVersion": "1",
            "CFBundleExecutable": "Sbobina",
            "CFBundlePackageType": "APPL",
            "CFBundleName": "Sbobina",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: app.appending(path: "Contents/Info.plist"))

        let executable = macOS.appending(path: "Sbobina")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        if signed {
            try run("/usr/bin/codesign", "--force", "--sign", "-", "--identifier", identifier, app.path)
        }
        return app
    }

    static func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.executableLoad, userInfo: [NSFilePathErrorKey: tool])
        }
    }
}
