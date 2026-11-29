import Foundation
import Testing
@testable import SbobinaKit

@MainActor
@Suite("Modello dell'app")
struct AppModelTests {
    /// Tutto ciò che serve a un test: modello, cartelle temporanee, chiavi finte.
    struct Environment {
        let model: AppModel
        let secrets: InMemorySecretStore
        let loginItem: FakeLoginItem
        let defaults: UserDefaults
        let root: URL

        var transcripts: URL { root.appending(path: "Trascrizioni") }

        func audio(named name: String = "voce.wav") throws -> URL {
            let url = root.appending(path: name)
            try Fixtures.writeWAV(to: url)
            return url
        }
    }

    private func makeEnvironment(
        apiKey: String? = "chiave-di-prova-1234",
        handler: @escaping StubProtocol.Handler = { _ in (200, Fixtures.listen(transcript: "Testo di prova.")) }
    ) throws -> Environment {
        let root = try Fixtures.temporaryDirectory()
        let server = StubProtocol.server(handler)
        let secrets = InMemorySecretStore(apiKey)
        let loginItem = FakeLoginItem()
        let defaults = UserDefaults(suiteName: "sbobina.tests.\(UUID().uuidString)")!
        let model = AppModel(
            secrets: secrets,
            store: TranscriptStore(directory: root.appending(path: "Trascrizioni")),
            defaults: defaults,
            loginItem: loginItem,
            makeClient: { DeepgramClient(apiKey: $0, baseURL: server.baseURL, session: server.session) }
        )
        return Environment(model: model, secrets: secrets, loginItem: loginItem, defaults: defaults, root: root)
    }

    /// Aspetta che la condizione diventi vera, al massimo per qualche secondo.
    private func wait(_ comment: Comment, until condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition(), comment)
    }

    private static let balanceHandler: StubProtocol.Handler = { request in
        switch request.url?.path() {
        case "/v1/projects": (200, Fixtures.projects)
        case "/v1/projects/p-1/balances": (200, #"{"balances":[{"amount":42,"units":"usd"}]}"#)
        default: (200, Fixtures.listen(transcript: "Testo di prova."))
        }
    }

    // MARK: Coda

    @Test("Un file trascinato diventa un file di testo in Trascrizioni")
    func transcribesAndSaves() async throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        var finished: [TranscriptionJob] = []
        env.model.onJobFinished = { finished.append($0) }

        env.model.enqueue([try env.audio(named: "Riunione.wav")])
        try await wait("il file viene trascritto") { env.model.jobs.first?.state.isFinished == true }

        let expected = env.transcripts.appending(path: "Riunione.txt")
        #expect(env.model.jobs.first?.state == .done(expected))
        #expect(try String(contentsOf: expected, encoding: .utf8) == "Testo di prova.\n")
        #expect(finished.map(\.name) == ["Riunione.wav"])
        #expect(env.model.activity == .idle)
    }

    @Test("Più file vengono lavorati tutti, il più recente in cima")
    func processesWholeQueue() async throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio(named: "uno.wav"), try env.audio(named: "due.wav")])
        try await wait("la coda si svuota") { env.model.jobs.allSatisfy(\.state.isFinished) }

        #expect(env.model.jobs.map(\.name) == ["due.wav", "uno.wav"])
        let saved = try FileManager.default.contentsOfDirectory(atPath: env.transcripts.path).sorted()
        #expect(saved == ["due.txt", "uno.txt"])
    }

    @Test("Un formato non supportato compare come errore e non parte")
    func rejectsUnsupportedFiles() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([env.root.appending(path: "Appunti.pdf")])

        #expect(env.model.jobs.first?.state == .failed("Formato non supportato."))
        #expect(!FileManager.default.fileExists(atPath: env.transcripts.path))
    }

    @Test("Senza chiave API il file non parte e dice cosa fare")
    func requiresAPIKey() throws {
        let env = try makeEnvironment(apiKey: nil)
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio()])

        #expect(env.model.jobs.first?.state == .failed("Aggiungi la chiave API nelle Impostazioni."))
    }

    @Test("L'errore di Deepgram finisce nella riga del file")
    func surfacesServerErrors() async throws {
        let env = try makeEnvironment { _ in (402, "{}") }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio()])
        try await wait("il file fallisce") { env.model.jobs.first?.state.isFinished == true }

        #expect(env.model.jobs.first?.state == .failed("Credito Deepgram esaurito."))
    }

    @Test("Un file concluso si può togliere dall'elenco")
    func removesFinishedJobs() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        env.model.enqueue([env.root.appending(path: "Appunti.pdf")])

        env.model.remove(try #require(env.model.jobs.first?.id))

        #expect(env.model.jobs.isEmpty)
    }

    @Test("L'elenco tiene solo gli ultimi file")
    func keepsListShort() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue((1...8).map { env.root.appending(path: "nota-\($0).pdf") })

        #expect(env.model.jobs.count == 5)
        #expect(env.model.jobs.first?.name == "nota-8.pdf")
    }

    // MARK: Chiave e saldo

    @Test("Salvare la chiave la mette nel portachiavi, la verifica e carica il saldo")
    func savingKeyVerifiesIt() async throws {
        let env = try makeEnvironment(apiKey: nil, handler: Self.balanceHandler)
        defer { try? FileManager.default.removeItem(at: env.root) }
        #expect(!env.model.hasAPIKey)

        env.model.saveAPIKey("  nuova-chiave-9876\n")
        #expect(env.model.keyCheck == .checking)
        try await wait("la chiave viene verificata") { env.model.keyCheck != .checking }

        #expect(env.secrets.read() == "nuova-chiave-9876")
        #expect(env.model.hasAPIKey)
        #expect(env.model.keyHint == "9876")
        #expect(env.model.keyCheck == .valid)
        #expect(env.model.balance == Balance(amount: 42, units: "usd"))
        #expect(env.model.balanceIssue == nil)
    }

    @Test("Una chiave rifiutata da Deepgram viene segnalata")
    func invalidKey() async throws {
        let env = try makeEnvironment(apiKey: nil) { _ in (401, "{}") }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.saveAPIKey("sbagliata")
        try await wait("la verifica finisce") { env.model.keyCheck != .checking }

        #expect(env.model.keyCheck == .invalid)
        #expect(env.model.balance == nil)
        #expect(env.model.balanceIssue == "Chiave non valida")
    }

    @Test("Una chiave senza accesso alla fatturazione resta valida")
    func keyWithoutBillingAccess() async throws {
        let env = try makeEnvironment(apiKey: nil) { request in
            request.url?.path() == "/v1/projects" ? (200, Fixtures.projects) : (403, "{}")
        }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.saveAPIKey("solo-trascrizione")
        try await wait("la verifica finisce") { env.model.keyCheck != .checking }

        #expect(env.model.keyCheck == .valid)
        #expect(env.model.balanceIssue == "Non visibile con questa chiave")
    }

    @Test("Rimuovere la chiave la cancella e azzera il saldo")
    func removingKey() async throws {
        let env = try makeEnvironment(handler: Self.balanceHandler)
        defer { try? FileManager.default.removeItem(at: env.root) }
        env.model.refreshBalance(force: true)
        try await wait("il saldo arriva") { env.model.balance != nil }

        env.model.removeAPIKey()

        #expect(env.secrets.read() == nil)
        #expect(!env.model.hasAPIKey)
        #expect(env.model.balance == nil)
        #expect(env.model.keyHint == nil)
    }

    // MARK: Impostazioni

    @Test("La lingua scelta resta al prossimo avvio")
    func languagePersists() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        #expect(env.model.language == .auto)

        env.model.setLanguage(.it)

        let relaunched = AppModel(
            secrets: env.secrets,
            store: TranscriptStore(directory: env.transcripts),
            defaults: env.defaults,
            loginItem: env.loginItem,
            makeClient: { DeepgramClient(apiKey: $0) }
        )
        #expect(relaunched.language == .it)
    }

    @Test("L'interruttore di avvio al login riflette lo stato reale")
    func launchAtLogin() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        #expect(!env.model.launchAtLogin)

        env.model.setLaunchAtLogin(true)
        #expect(env.loginItem.isEnabled)
        #expect(env.model.launchAtLogin)

        env.model.setLaunchAtLogin(false)
        #expect(!env.model.launchAtLogin)
    }

    @Test("L'indirizzo di sviluppo vale solo per questo computer")
    func developmentServerMustBeLocal() throws {
        let defaults = UserDefaults(suiteName: "sbobina.tests.\(UUID().uuidString)")!

        #expect(AppModel.apiBaseURL(from: defaults) == DeepgramClient.productionURL)

        defaults.set("http://127.0.0.1:18765", forKey: "apiBaseURL")
        #expect(AppModel.apiBaseURL(from: defaults).absoluteString == "http://127.0.0.1:18765")

        defaults.set("https://altrove.example.com", forKey: "apiBaseURL")
        #expect(AppModel.apiBaseURL(from: defaults) == DeepgramClient.productionURL)
    }
}
