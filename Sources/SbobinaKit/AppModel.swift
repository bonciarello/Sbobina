import AppKit
import Observation

/// Stato dell'app: coda dei file, motore di trascrizione, saldo, impostazioni.
@MainActor
@Observable
public final class AppModel {
    public enum Screen: Sendable {
        case main, settings, revision
    }

    /// Esito del controllo della chiave appena salvata.
    public enum KeyCheck: Equatable, Sendable {
        case idle, checking, valid, invalid
        case unverified(String)
    }

    /// Riassunto per l'icona nella barra dei menu.
    public enum Activity: Equatable, Sendable {
        case idle
        /// Caricamento su Deepgram o trascrizione locale, con la frazione completata.
        case progress(Double)
        case working
    }

    /// Download di un modello Whisper in corso.
    public struct ModelDownload: Equatable, Sendable {
        public let model: WhisperModel
        public var phase: ModelDownloadPhase

        public init(model: WhisperModel, phase: ModelDownloadPhase) {
            self.model = model
            self.phase = phase
        }
    }

    public typealias ModelDownloading = @Sendable (
        WhisperModel,
        WhisperModelStore,
        @escaping @Sendable (ModelDownloadPhase) -> Void
    ) async throws -> Void

    public var screen: Screen = .main

    /// Dal più recente al più vecchio.
    public private(set) var jobs: [TranscriptionJob] = []
    public private(set) var balance: Balance?
    /// Perché il saldo non è disponibile, in poche parole.
    public private(set) var balanceIssue: String?
    public private(set) var isLoadingBalance = false
    public private(set) var keyCheck: KeyCheck = .idle
    public private(set) var language: TranscriptionLanguage
    public private(set) var launchAtLogin = false
    public private(set) var loginItemIssue: String?

    public private(set) var engine: TranscriptionEngine
    /// Qualità scelta per Whisper locale.
    public private(set) var whisperModel: WhisperModel
    public private(set) var installedModels: Set<WhisperModel>
    public private(set) var modelDownload: ModelDownload?
    /// Perché l'ultimo download non è riuscito.
    public private(set) var modelIssue: String?

    /// Chiamata quando un file è stato trascritto o è fallito.
    @ObservationIgnored public var onJobFinished: ((TranscriptionJob) -> Void)?

    private var apiKey: String?

    private let secrets: any SecretStore
    private let store: TranscriptStore
    private let defaults: UserDefaults
    private let loginItem: any LoginItemControlling
    private let makeClient: @Sendable (String) -> DeepgramClient
    private let models: WhisperModelStore
    private let whisper: any LocalTranscriber
    private let downloadModel: ModelDownloading
    /// Revisione del testo con l'AI, con le sue impostazioni.
    public let revision: RevisionSettings

    @ObservationIgnored private var activeJob: (id: TranscriptionJob.ID, task: Task<Void, Never>)?
    @ObservationIgnored private var balanceTask: Task<Void, Never>?
    @ObservationIgnored private var balanceFetchedAt: Date?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?

    private static let languageKey = "language"
    private static let engineKey = "engine"
    private static let whisperModelKey = "whisperModel"
    private static let visibleJobs = 5

    public init(
        secrets: any SecretStore,
        store: TranscriptStore,
        defaults: UserDefaults,
        loginItem: any LoginItemControlling,
        makeClient: @escaping @Sendable (String) -> DeepgramClient,
        models: WhisperModelStore,
        whisper: any LocalTranscriber,
        downloadModel: @escaping ModelDownloading,
        revision: RevisionSettings
    ) {
        self.secrets = secrets
        self.store = store
        self.defaults = defaults
        self.loginItem = loginItem
        self.makeClient = makeClient
        self.models = models
        self.whisper = whisper
        self.downloadModel = downloadModel
        self.revision = revision

        apiKey = secrets.read().flatMap { $0.isEmpty ? nil : $0 }
        language = defaults.string(forKey: Self.languageKey)
            .flatMap(TranscriptionLanguage.init(rawValue:)) ?? .auto
        engine = defaults.string(forKey: Self.engineKey)
            .flatMap(TranscriptionEngine.init(rawValue:)) ?? .deepgram
        whisperModel = defaults.string(forKey: Self.whisperModelKey)
            .flatMap(WhisperModel.init(rawValue:)) ?? .recommended
        installedModels = models.installedModels()
        launchAtLogin = loginItem.isEnabled
    }

    /// Configurazione reale: Portachiavi, `~/Documenti/Trascrizioni`, API di Deepgram,
    /// modelli Whisper in `~/Library/Application Support/Sbobina/Modelli`.
    public static func live() -> AppModel {
        let defaults = UserDefaults.standard
        let baseURL = apiBaseURL(from: defaults)
        let downloader = WhisperModelDownloader()
        return AppModel(
            secrets: KeychainStore(
                service: Bundle.main.bundleIdentifier ?? "io.github.bonciarello.Sbobina",
                account: "deepgram-api-key"
            ),
            store: .documents,
            defaults: defaults,
            loginItem: SystemLoginItem(),
            makeClient: { DeepgramClient(apiKey: $0, baseURL: baseURL) },
            models: .applicationSupport,
            whisper: WhisperEngine(),
            downloadModel: { try await downloader.download($0, into: $1, onPhase: $2) },
            revision: .live(defaults: defaults)
        )
    }

    /// Per lo sviluppo si può puntare l'app a un finto server locale
    /// (`defaults write … apiBaseURL http://127.0.0.1:18765`). Sono ammessi solo
    /// indirizzi locali, così la chiave non può finire su un altro host.
    static func apiBaseURL(from defaults: UserDefaults) -> URL {
        guard let raw = defaults.string(forKey: "apiBaseURL"),
              let url = URL(string: raw),
              let host = url.host(),
              ["localhost", "127.0.0.1"].contains(host)
        else { return DeepgramClient.productionURL }
        return url
    }

    // MARK: Coda

    public var activity: Activity {
        guard let active = jobs.first(where: \.state.isActive) else { return .idle }
        switch active.state {
        case .uploading(let fraction), .recognizing(let fraction), .revising(let fraction, _): return .progress(fraction)
        default: return .working
        }
    }

    /// Vero mentre l'app lavora a un file o scarica un modello: chiuderla adesso farebbe perdere il lavoro.
    public var isBusy: Bool {
        activity != .idle || modelDownload != nil
    }

    /// Mette in coda i file; quelli non supportati compaiono subito come errore.
    public func enqueue(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }

        for url in files {
            let state: TranscriptionJob.State = if !Media.isSupported(url) {
                .failed("Formato non supportato.")
            } else if let setupIssue {
                .failed(setupIssue)
            } else {
                .queued
            }
            jobs.insert(TranscriptionJob(source: url, state: state), at: 0)
        }
        trimFinishedJobs()
        screen = .main
        startNextJob()
    }

    /// Annulla un file in lavorazione o toglie dall'elenco uno già concluso.
    public func remove(_ id: TranscriptionJob.ID) {
        if activeJob?.id == id {
            activeJob?.task.cancel()
        } else {
            jobs.removeAll { $0.id == id }
        }
    }

    private func startNextJob() {
        // I file vengono lavorati uno alla volta, nell'ordine in cui sono arrivati.
        guard activeJob == nil else { return }
        guard let next = jobs.last(where: { $0.state == .queued }) else {
            // Coda vuota: il modello Whisper non deve restare in memoria per niente.
            whisper.unload()
            return
        }
        let task = Task { [weak self] in
            await self?.process(next.id, source: next.source)
            self?.activeJob = nil
            self?.startNextJob()
        }
        activeJob = (next.id, task)
    }

    private func process(_ id: TranscriptionJob.ID, source: URL) async {
        // Il motore viene fissato all'avvio: cambiarlo dalle impostazioni vale per i file successivi.
        if let setupIssue {
            setState(.failed(setupIssue), for: id)
        } else {
            switch engine {
            case .deepgram: await processWithDeepgram(id, source: source)
            case .whisper: await processLocally(id, source: source, model: whisperModel)
            }
        }

        if let job = jobs.first(where: { $0.id == id }) {
            onJobFinished?(job)
        }
    }

    private func processWithDeepgram(_ id: TranscriptionJob.ID, source: URL) async {
        guard let apiKey else { return }

        var temporaryFile: URL?
        defer {
            if let temporaryFile { try? FileManager.default.removeItem(at: temporaryFile) }
        }

        do {
            setState(.preparing, for: id)
            let media = try await Media.prepare(source)
            if media.isTemporary { temporaryFile = media.url }
            try Task.checkCancellation()

            setState(.uploading(0), for: id)
            let transcript = try await makeClient(apiKey).transcribe(
                fileURL: media.url,
                contentType: media.contentType,
                language: language
            ) { [weak self] fraction in
                Task { @MainActor in self?.uploadProgressed(to: fraction, for: id) }
            }

            try await save(transcript, from: source, for: id)
            refreshBalance(force: true)
        } catch where Self.isCancellation(error) {
            jobs.removeAll { $0.id == id }
        } catch {
            setState(.failed(error.localizedDescription), for: id)
        }
    }

    private func processLocally(_ id: TranscriptionJob.ID, source: URL, model: WhisperModel) async {
        do {
            setState(.preparing, for: id)
            let transcript = try await whisper.transcribe(
                fileURL: source,
                modelURL: models.url(for: model),
                language: language
            ) { [weak self] phase in
                Task { @MainActor in self?.localPhaseChanged(to: phase, for: id) }
            }
            try Task.checkCancellation()
            try await save(transcript, from: source, for: id)
        } catch where Self.isCancellation(error) {
            jobs.removeAll { $0.id == id }
        } catch {
            setState(.failed(error.localizedDescription), for: id)
        }
    }

    private func save(_ transcript: Transcript, from source: URL, for id: TranscriptionJob.ID) async throws {
        let (text, note) = try await revise(transcript.text, for: id)

        // La prima scrittura in Documenti fa comparire la richiesta di permesso
        // di macOS: fuori dal thread principale non blocca l'interfaccia.
        let store = store
        let saved = try await Task.detached {
            try store.save(text, sourceName: source.lastPathComponent)
        }.value
        setState(.done(saved), for: id)
        if let index = jobs.firstIndex(where: { $0.id == id }) { jobs[index].note = note }
    }

    /// Passa il testo all'AI se la revisione è accesa. Se nessun servizio riesce a rileggerlo,
    /// resta il testo originale: la trascrizione non va mai persa.
    private func revise(_ text: String, for id: TranscriptionJob.ID) async throws -> (String, TranscriptionJob.Note?) {
        guard revision.isEnabled else { return (text, nil) }
        guard let reviser = revision.makeReviser() else {
            return (text, .warning("Senza revisione: aggiungi una chiave o attiva Ollama nelle Impostazioni."))
        }

        setState(.revising(0, reviser.steps[0].provider), for: id)
        do {
            let outcome = try await reviser.revise(text) { [weak self] fraction, provider in
                Task { @MainActor in self?.revisionProgressed(to: fraction, provider: provider, for: id) }
            }
            try Task.checkCancellation()
            revision.refreshBalances(force: true)
            let names = outcome.providers.map(\.label).joined(separator: " e ")
            if outcome.skipped.isEmpty {
                return (outcome.text, .info("Rivista con \(names)"))
            }
            let reasons = outcome.skipped.map { "\($0.provider.label): \($0.reason)" }.joined(separator: "; ")
            return (outcome.text, .info("Rivista con \(names) (\(reasons))"))
        } catch let failure as RevisionFailure {
            revision.refreshBalances(force: true)
            return (text, .warning("Senza revisione. \(failure.localizedDescription)."))
        }
    }

    private func revisionProgressed(to fraction: Double, provider: RevisionProvider, for id: TranscriptionJob.ID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              case .revising(let current, let currentProvider) = jobs[index].state
        else { return }
        // Gli aggiornamenti possono arrivare fuori ordine: l'avanzamento non torna indietro.
        if fraction > current || (fraction == current && provider != currentProvider) {
            jobs[index].state = .revising(fraction, provider)
        }
    }

    private func localPhaseChanged(to phase: LocalTranscriptionPhase, for id: TranscriptionJob.ID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }), jobs[index].state.isActive else { return }
        switch (phase, jobs[index].state) {
        case (.decoding, _):
            jobs[index].state = .preparing
        case (.loadingModel, _):
            jobs[index].state = .loadingModel
        case (.transcribing(let fraction), .recognizing(let current)) where fraction <= current:
            // Gli aggiornamenti possono arrivare fuori ordine.
            break
        case (.transcribing(let fraction), _):
            jobs[index].state = .recognizing(fraction)
        }
    }

    private func uploadProgressed(to fraction: Double, for id: TranscriptionJob.ID) {
        // Gli aggiornamenti arrivano da un'altra coda e possono giungere fuori ordine.
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              case .uploading(let current) = jobs[index].state
        else { return }
        if fraction >= 1 {
            jobs[index].state = .transcribing
        } else if fraction > current {
            jobs[index].state = .uploading(fraction)
        }
    }

    private func setState(_ state: TranscriptionJob.State, for id: TranscriptionJob.ID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].state = state
    }

    private func trimFinishedJobs() {
        while jobs.count > Self.visibleJobs,
              let oldest = jobs.lastIndex(where: \.state.isFinished) {
            jobs.remove(at: oldest)
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    // MARK: Saldo

    /// Aggiorna il saldo. Senza `force` lo fa al massimo una volta al minuto.
    public func refreshBalance(force: Bool = false) {
        if !force, let balanceFetchedAt, Date.now.timeIntervalSince(balanceFetchedAt) < 60 { return }
        loadBalance(verifyingKey: false)
    }

    private func loadBalance(verifyingKey: Bool) {
        guard let apiKey else { return }
        balanceTask?.cancel()
        isLoadingBalance = true
        if verifyingKey { keyCheck = .checking }

        let client = makeClient(apiKey)
        balanceTask = Task { [weak self] in
            let result: Result<Balance, any Error>
            do {
                result = .success(try await client.balance())
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled, let self else { return }
            self.balanceLoaded(result, verifyingKey: verifyingKey)
        }
    }

    private func balanceLoaded(_ result: Result<Balance, any Error>, verifyingKey: Bool) {
        isLoadingBalance = false
        balanceFetchedAt = .now

        switch result {
        case .success(let value):
            balance = value
            balanceIssue = nil
            if verifyingKey { keyCheck = .valid }
        case .failure(DeepgramError.invalidKey):
            balance = nil
            balanceIssue = "Chiave non valida"
            keyCheck = .invalid
        case .failure(DeepgramError.forbidden):
            // La chiave funziona ma non può leggere i dati di fatturazione.
            balance = nil
            balanceIssue = "Non visibile con questa chiave"
            if verifyingKey { keyCheck = .valid }
        case .failure(let error):
            balanceIssue = "Non disponibile"
            if verifyingKey { keyCheck = .unverified(error.localizedDescription) }
        }
    }

    // MARK: Motore

    /// Cosa manca perché il motore scelto possa trascrivere; `nil` se è pronto.
    public var setupIssue: String? {
        switch engine {
        case .deepgram:
            hasAPIKey ? nil : "Aggiungi la chiave API nelle Impostazioni."
        case .whisper:
            installedModels.contains(whisperModel) ? nil : "Scarica il modello Whisper nelle Impostazioni."
        }
    }

    public var isReady: Bool { setupIssue == nil }

    public func setEngine(_ engine: TranscriptionEngine) {
        self.engine = engine
        defaults.set(engine.rawValue, forKey: Self.engineKey)
        if engine == .deepgram { refreshBalance() }
    }

    public func setWhisperModel(_ model: WhisperModel) {
        whisperModel = model
        defaults.set(model.rawValue, forKey: Self.whisperModelKey)
        modelIssue = nil
    }

    /// Scarica il modello della qualità scelta. Un download alla volta.
    public func downloadWhisperModel() {
        guard modelDownload == nil, !installedModels.contains(whisperModel) else { return }
        let model = whisperModel
        let store = models
        modelIssue = nil
        modelDownload = ModelDownload(model: model, phase: .downloading(0))

        let download = downloadModel
        downloadTask = Task { [weak self] in
            let result: Result<Void, any Error>
            do {
                try await download(model, store) { phase in
                    Task { @MainActor in self?.downloadProgressed(to: phase, for: model) }
                }
                result = .success(())
            } catch {
                result = .failure(error)
            }
            self?.downloadFinished(model, result: result)
        }
    }

    public func cancelModelDownload() {
        downloadTask?.cancel()
    }

    /// Cancella dal disco i modelli diversi da quello scelto.
    public func deleteOtherModels() {
        for model in installedModels where model != whisperModel {
            try? models.delete(model)
        }
        installedModels = models.installedModels()
    }

    public func deleteWhisperModel() {
        guard activity == .idle else { return }
        whisper.unload()
        try? models.delete(whisperModel)
        installedModels = models.installedModels()
    }

    /// Spazio occupato dai modelli scaricati diversi da quello scelto.
    public var otherModelsSize: Int64 {
        installedModels.filter { $0 != whisperModel }.reduce(0) { $0 + $1.byteCount }
    }

    private func downloadProgressed(to phase: ModelDownloadPhase, for model: WhisperModel) {
        guard modelDownload?.model == model else { return }
        if case .downloading(let fraction) = phase,
           case .downloading(let current)? = modelDownload?.phase,
           fraction <= current { return }
        modelDownload?.phase = phase
    }

    private func downloadFinished(_ model: WhisperModel, result: Result<Void, any Error>) {
        downloadTask = nil
        modelDownload = nil
        installedModels = models.installedModels()
        if case .failure(let error) = result, !Self.isCancellation(error) {
            modelIssue = error.localizedDescription
        }
    }

    // MARK: Chiave API

    public var hasAPIKey: Bool { apiKey != nil }

    /// Ultimi caratteri della chiave salvata, per riconoscerla senza mostrarla.
    public var keyHint: String? {
        apiKey.map { String($0.suffix(4)) }
    }

    public func saveAPIKey(_ rawValue: String) {
        let key = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try secrets.save(key)
        } catch {
            keyCheck = .unverified(error.localizedDescription)
            return
        }
        apiKey = key
        balance = nil
        balanceIssue = nil
        loadBalance(verifyingKey: true)
    }

    public func removeAPIKey() {
        try? secrets.delete()
        balanceTask?.cancel()
        apiKey = nil
        balance = nil
        balanceIssue = nil
        isLoadingBalance = false
        balanceFetchedAt = nil
        keyCheck = .idle
    }

    // MARK: Impostazioni

    public func setLanguage(_ language: TranscriptionLanguage) {
        self.language = language
        defaults.set(language.rawValue, forKey: Self.languageKey)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            loginItemIssue = nil
        } catch {
            loginItemIssue = "Non è stato possibile cambiare l'avvio automatico."
        }
        launchAtLogin = loginItem.isEnabled
    }

    /// Da chiamare quando il popover sta per aprirsi.
    public func refreshOnOpen() {
        launchAtLogin = loginItem.isEnabled
        if modelDownload == nil { installedModels = models.installedModels() }
        if engine == .deepgram { refreshBalance() }
        revision.refreshBalances()
    }

    // MARK: File

    public func openTranscriptsFolder() {
        let store = store
        Task {
            let directory = try? await Task.detached { try store.ensureDirectory() }.value
            if let directory { NSWorkspace.shared.open(directory) }
        }
    }

    public func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Media.pickerTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Trascrivi"
        panel.message = "Scegli gli audio o i video da trascrivere"
        guard panel.runModal() == .OK else { return }
        enqueue(panel.urls)
    }

    // MARK: Anteprime

    /// Imposta uno stato fittizio. Serve solo ad anteprime e generazione delle immagini.
    public func applyPreviewState(
        jobs: [TranscriptionJob] = [],
        balance: Balance? = nil,
        balanceIssue: String? = nil,
        keyCheck: KeyCheck = .idle,
        screen: Screen = .main,
        engine: TranscriptionEngine = .deepgram,
        whisperModel: WhisperModel = .recommended,
        installedModels: Set<WhisperModel> = [],
        modelDownload: ModelDownload? = nil
    ) {
        self.jobs = jobs
        self.balance = balance
        self.balanceIssue = balanceIssue
        self.keyCheck = keyCheck
        self.screen = screen
        self.engine = engine
        self.whisperModel = whisperModel
        self.installedModels = installedModels
        self.modelDownload = modelDownload
        balanceFetchedAt = .now
    }
}
