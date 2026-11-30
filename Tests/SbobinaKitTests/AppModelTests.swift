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
        let whisper: FakeWhisper

        var transcripts: URL { root.appending(path: "Trascrizioni") }
        var models: WhisperModelStore { WhisperModelStore(directory: root.appending(path: "Modelli")) }

        /// Crea un finto modello installato: un file della dimensione giusta, senza contenuto.
        func installFakeModel(_ model: WhisperModel) throws {
            try FileManager.default.createDirectory(at: models.directory, withIntermediateDirectories: true)
            let file = models.url(for: model)
            FileManager.default.createFile(atPath: file.path, contents: nil)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(model.byteCount))
            try handle.close()
        }

        func audio(named name: String = "voce.wav") throws -> URL {
            let url = root.appending(path: name)
            try Fixtures.writeWAV(to: url)
            return url
        }
    }

    private func makeEnvironment(
        apiKey: String? = "chiave-di-prova-1234",
        whisper: FakeWhisper = FakeWhisper(),
        handler: @escaping StubProtocol.Handler = { _ in (200, Fixtures.listen(transcript: "Testo di prova.")) },
        downloadModel: AppModel.ModelDownloading? = nil,
        revision: ((UserDefaults) -> RevisionSettings)? = nil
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
            makeClient: { DeepgramClient(apiKey: $0, baseURL: server.baseURL, session: server.session) },
            models: WhisperModelStore(directory: root.appending(path: "Modelli")),
            whisper: whisper,
            downloadModel: downloadModel ?? { _, _, _ in },
            revision: revision?(defaults) ?? RevisionSettings(
                defaults: defaults,
                secrets: { _ in InMemorySecretStore(nil) },
                makeClient: { RevisionClient(provider: $0, apiKey: $1, model: $2, baseURL: $3) }
            )
        )
        return Environment(
            model: model, secrets: secrets, loginItem: loginItem, defaults: defaults, root: root, whisper: whisper
        )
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

        let relaunched = relaunch(env)
        #expect(relaunched.language == .it)
    }

    private func relaunch(_ env: Environment) -> AppModel {
        AppModel(
            secrets: env.secrets,
            store: TranscriptStore(directory: env.transcripts),
            defaults: env.defaults,
            loginItem: env.loginItem,
            makeClient: { DeepgramClient(apiKey: $0) },
            models: env.models,
            whisper: env.whisper,
            downloadModel: { _, _, _ in },
            revision: RevisionSettings(
                defaults: env.defaults,
                secrets: { _ in InMemorySecretStore(nil) },
                makeClient: { RevisionClient(provider: $0, apiKey: $1, model: $2, baseURL: $3) }
            )
        )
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

    // MARK: Whisper locale

    @Test("Motore e qualità scelti restano al prossimo avvio")
    func engineChoicePersists() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        #expect(env.model.engine == .deepgram)
        #expect(env.model.whisperModel == .recommended)

        env.model.setEngine(.whisper)
        env.model.setWhisperModel(.rapida)

        let relaunched = relaunch(env)
        #expect(relaunched.engine == .whisper)
        #expect(relaunched.whisperModel == .rapida)
    }

    @Test("Con Whisper la chiave Deepgram non serve, ma serve il modello")
    func whisperNeedsModelNotKey() throws {
        let env = try makeEnvironment(apiKey: nil)
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.setEngine(.whisper)
        #expect(!env.model.isReady)
        env.model.enqueue([try env.audio()])
        #expect(env.model.jobs.first?.state == .failed("Scarica il modello Whisper nelle Impostazioni."))

        try env.installFakeModel(.accurata)
        env.model.refreshOnOpen()
        #expect(env.model.isReady)
    }

    @Test("Con Whisper il file viene trascritto sul Mac, senza chiamare Deepgram")
    func transcribesLocally() async throws {
        let env = try makeEnvironment(apiKey: nil, whisper: FakeWhisper(text: "Testo locale.")) { request in
            Issue.record("Nessuna chiamata di rete attesa: \(request.url?.absoluteString ?? "")")
            return (500, "{}")
        }
        defer { try? FileManager.default.removeItem(at: env.root) }
        try env.installFakeModel(.bilanciata)
        env.model.refreshOnOpen()
        env.model.setEngine(.whisper)
        env.model.setWhisperModel(.bilanciata)
        var finished: [TranscriptionJob] = []
        env.model.onJobFinished = { finished.append($0) }

        env.model.enqueue([try env.audio(named: "Lezione.wav")])
        try await wait("il file viene trascritto") { env.model.jobs.first?.state.isFinished == true }

        let expected = env.transcripts.appending(path: "Lezione.txt")
        #expect(env.model.jobs.first?.state == .done(expected))
        #expect(try String(contentsOf: expected, encoding: .utf8) == "Testo locale.\n")
        #expect(finished.map(\.name) == ["Lezione.wav"])
        #expect(env.whisper.requests.map(\.lastPathComponent) == [WhisperModel.bilanciata.fileName])
        try await wait("il modello esce dalla memoria a coda vuota") { env.whisper.unloadCount > 0 }
    }

    @Test("L'avanzamento di Whisper arriva alla riga del file e all'icona")
    func reportsLocalProgress() async throws {
        let whisper = FakeWhisper(pausesAt: 0.5)
        let env = try makeEnvironment(whisper: whisper)
        defer { try? FileManager.default.removeItem(at: env.root) }
        try env.installFakeModel(.accurata)
        env.model.refreshOnOpen()
        env.model.setEngine(.whisper)

        env.model.enqueue([try env.audio()])
        try await wait("la trascrizione è a metà") { env.model.jobs.first?.state == .recognizing(0.5) }
        #expect(env.model.activity == .progress(0.5))

        // Annullare toglie il file dall'elenco, come con Deepgram.
        env.model.remove(try #require(env.model.jobs.first?.id))
        try await wait("il file sparisce") { env.model.jobs.isEmpty }
        #expect(env.model.activity == .idle)
    }

    @Test("Un errore di Whisper finisce nella riga del file")
    func surfacesLocalErrors() async throws {
        let env = try makeEnvironment(whisper: FakeWhisper(error: MediaError.unsupportedLocally))
        defer { try? FileManager.default.removeItem(at: env.root) }
        try env.installFakeModel(.accurata)
        env.model.refreshOnOpen()
        env.model.setEngine(.whisper)

        env.model.enqueue([try env.audio()])
        try await wait("il file fallisce") { env.model.jobs.first?.state.isFinished == true }

        #expect(env.model.jobs.first?.state == .failed(MediaError.unsupportedLocally.localizedDescription))
    }

    @Test("Scaricare un modello mostra l'avanzamento e poi lo rende disponibile")
    func downloadsModel() async throws {
        let gate = Gate()
        let env = try makeEnvironment(downloadModel: { model, store, onPhase in
            onPhase(.downloading(0.25))
            await gate.wait()
            onPhase(.verifying)
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: store.url(for: model).path, contents: nil)
            let handle = try FileHandle(forWritingTo: store.url(for: model))
            try handle.truncate(atOffset: UInt64(model.byteCount))
            try handle.close()
        })
        defer { try? FileManager.default.removeItem(at: env.root) }
        env.model.setEngine(.whisper)
        env.model.setWhisperModel(.rapida)

        env.model.downloadWhisperModel()
        try await wait("il download avanza") {
            env.model.modelDownload == .init(model: .rapida, phase: .downloading(0.25))
        }
        #expect(!env.model.isReady)

        await gate.open()
        try await wait("il download finisce") { env.model.modelDownload == nil }
        #expect(env.model.installedModels == [.rapida])
        #expect(env.model.isReady)
        #expect(env.model.modelIssue == nil)
    }

    @Test("Un download fallito lascia un messaggio, uno annullato no")
    func downloadFailures() async throws {
        let env = try makeEnvironment(downloadModel: { _, _, _ in
            throw ModelDownloadError.corrupted
        })
        defer { try? FileManager.default.removeItem(at: env.root) }
        env.model.setEngine(.whisper)

        env.model.downloadWhisperModel()
        try await wait("il download fallisce") { env.model.modelDownload == nil }
        #expect(env.model.modelIssue == ModelDownloadError.corrupted.localizedDescription)

        let cancelled = try makeEnvironment(downloadModel: { _, _, _ in
            try await Task.sleep(for: .seconds(30))
        })
        defer { try? FileManager.default.removeItem(at: cancelled.root) }
        cancelled.model.setEngine(.whisper)
        cancelled.model.downloadWhisperModel()
        #expect(cancelled.model.modelDownload != nil)
        cancelled.model.cancelModelDownload()
        try await wait("il download si ferma") { cancelled.model.modelDownload == nil }
        #expect(cancelled.model.modelIssue == nil)
        #expect(cancelled.model.installedModels.isEmpty)
    }

    @Test("Eliminare i modelli libera il disco")
    func deletesModels() throws {
        let env = try makeEnvironment()
        defer { try? FileManager.default.removeItem(at: env.root) }
        try env.installFakeModel(.rapida)
        try env.installFakeModel(.massima)
        env.model.refreshOnOpen()
        env.model.setWhisperModel(.rapida)
        #expect(env.model.otherModelsSize == WhisperModel.massima.byteCount)

        env.model.deleteOtherModels()
        #expect(env.model.installedModels == [.rapida])
        #expect(env.model.otherModelsSize == 0)

        env.model.deleteWhisperModel()
        #expect(env.model.installedModels.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: env.models.url(for: .rapida).path))
    }

    // MARK: Revisione del testo

    /// Ambiente con Whisper finto e revisione accesa, con un finto server per i servizi di AI.
    private func makeRevisionEnvironment(
        keys: [RevisionProvider: String],
        order: [RevisionProvider]? = nil,
        handler: @escaping StubProtocol.Handler
    ) throws -> Environment {
        let server = StubProtocol.server(handler)
        let stores = Dictionary(uniqueKeysWithValues: RevisionProvider.allCases.map { ($0, InMemorySecretStore(keys[$0])) })
        let env = try makeEnvironment(apiKey: nil, whisper: FakeWhisper(text: "ehm allora oggi parliamo di contratti")) { _ in
            (500, "{}")
        } revision: { defaults in
            RevisionSettings(
                defaults: defaults,
                secrets: { stores[$0]! },
                makeClient: { provider, key, model, _ in RevisionClient(provider: provider, apiKey: key, model: model, baseURL: server.baseURL, session: server.session) }
            )
        }
        try env.installFakeModel(.bilanciata)
        env.model.refreshOnOpen()
        env.model.setEngine(.whisper)
        env.model.setWhisperModel(.bilanciata)
        env.model.revision.setEnabled(true)
        if let order {
            for provider in order.reversed() {
                while env.model.revision.order.first != provider { env.model.revision.move(provider, by: -1) }
            }
        }
        return env
    }

    @Test("Con la revisione accesa si salva il testo rivisto, con il servizio usato")
    func revisedTranscript() async throws {
        let env = try makeRevisionEnvironment(keys: [.deepSeek: "sk-ds"]) { request in
            switch request.url?.path() {
            case "/user/balance":
                return (200, #"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"4.20"}]}"#)
            default:
                #expect(request.url?.path() == "/chat/completions")
                return (200, #"{"choices":[{"finish_reason":"stop","message":{"content":"Allora, oggi parliamo di contratti."}}]}"#)
            }
        }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio(named: "Lezione.wav")])
        try await wait("il file viene trascritto e rivisto") { env.model.jobs.first?.state.isFinished == true }

        let expected = env.transcripts.appending(path: "Lezione.txt")
        #expect(env.model.jobs.first?.state == .done(expected))
        #expect(env.model.jobs.first?.note == .info("Rivista con DeepSeek"))
        #expect(try String(contentsOf: expected, encoding: .utf8) == "Allora, oggi parliamo di contratti.\n")
        // Dopo la revisione il saldo di DeepSeek viene riletto.
        try await wait("il saldo arriva") { env.model.revision.balances[.deepSeek] != nil && env.model.revision.balances[.deepSeek] != .loading }
        #expect(env.model.revision.balances[.deepSeek] == .value(ProviderBalance(balance: Balance(amount: 4.2, units: "usd"), isAvailable: true)))
    }

    @Test("Credito finito sul primo servizio: rivede il secondo e la riga lo dice")
    func revisionFallback() async throws {
        let env = try makeRevisionEnvironment(keys: [.openAI: "sk-oa", .deepSeek: "sk-ds"], order: [.openAI, .deepSeek]) { request in
            switch request.url?.path() {
            case "/v1/responses":
                (429, #"{"error":{"message":"You exceeded your current quota","type":"insufficient_quota","code":"insufficient_quota"}}"#)
            default:
                (200, #"{"choices":[{"finish_reason":"stop","message":{"content":"Allora, oggi parliamo di contratti."}}]}"#)
            }
        }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio(named: "Lezione.wav")])
        try await wait("il file viene rivisto dal secondo servizio") { env.model.jobs.first?.state.isFinished == true }
        #expect(env.model.jobs.first?.note == .info("Rivista con DeepSeek (OpenAI: credito esaurito)"))
    }

    @Test("Se nessun servizio riesce, si salva il testo originale con un avviso")
    func revisionFailureKeepsTranscript() async throws {
        let env = try makeRevisionEnvironment(keys: [.anthropic: "sk-ant"]) { _ in
            (401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)
        }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio(named: "Lezione.wav")])
        try await wait("il file viene salvato comunque") { env.model.jobs.first?.state.isFinished == true }

        let expected = env.transcripts.appending(path: "Lezione.txt")
        #expect(env.model.jobs.first?.state == .done(expected))
        #expect(env.model.jobs.first?.note == .warning("Senza revisione. Anthropic: chiave non valida."))
        #expect(try String(contentsOf: expected, encoding: .utf8) == "ehm allora oggi parliamo di contratti\n")
    }

    @Test("Revisione accesa senza chiavi: il testo si salva com'è e la riga lo segnala")
    func revisionWithoutKeys() async throws {
        let env = try makeRevisionEnvironment(keys: [:]) { request in
            Issue.record("Nessuna chiamata attesa: \(request.url?.absoluteString ?? "")")
            return (500, "{}")
        }
        defer { try? FileManager.default.removeItem(at: env.root) }

        env.model.enqueue([try env.audio(named: "Lezione.wav")])
        try await wait("il file viene salvato") { env.model.jobs.first?.state.isFinished == true }
        #expect(env.model.jobs.first?.note == .warning("Senza revisione: aggiungi una chiave o attiva Ollama nelle Impostazioni."))
    }

}

/// Finto Whisper: restituisce un testo fisso, opzionalmente fermandosi a metà.
final class FakeWhisper: LocalTranscriber, @unchecked Sendable {
    private let lock = NSLock()
    private let text: String
    private let error: (any Error)?
    private let pausesAt: Double?
    private var _requests: [URL] = []
    private var _unloadCount = 0

    init(text: String = "Testo di prova.", error: (any Error)? = nil, pausesAt: Double? = nil) {
        self.text = text
        self.error = error
        self.pausesAt = pausesAt
    }

    var requests: [URL] { lock.withLock { _requests } }
    var unloadCount: Int { lock.withLock { _unloadCount } }

    func transcribe(
        fileURL: URL,
        modelURL: URL,
        language: TranscriptionLanguage,
        onPhase: @escaping @Sendable (LocalTranscriptionPhase) -> Void
    ) async throws -> Transcript {
        lock.withLock { _requests.append(modelURL) }
        onPhase(.decoding)
        onPhase(.loadingModel)
        if let error { throw error }
        if let pausesAt {
            onPhase(.transcribing(pausesAt))
            // Resta qui finché il test non annulla.
            try await Task.sleep(for: .seconds(30))
        }
        onPhase(.transcribing(1))
        return Transcript(text: text)
    }

    func unload() {
        lock.withLock { _unloadCount += 1 }
    }
}

/// Fa aspettare un download finto finché il test non lo sblocca.
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}
