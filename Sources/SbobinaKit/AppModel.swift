import AppKit
import Observation

/// Stato dell'app: coda dei file, saldo, impostazioni.
@MainActor
@Observable
public final class AppModel {
    public enum Screen: Sendable {
        case main, settings
    }

    /// Esito del controllo della chiave appena salvata.
    public enum KeyCheck: Equatable, Sendable {
        case idle, checking, valid, invalid
        case unverified(String)
    }

    /// Riassunto per l'icona nella barra dei menu.
    public enum Activity: Equatable, Sendable {
        case idle
        case uploading(Double)
        case working
    }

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

    /// Chiamata quando un file è stato trascritto o è fallito.
    @ObservationIgnored public var onJobFinished: ((TranscriptionJob) -> Void)?

    private var apiKey: String?

    private let secrets: any SecretStore
    private let store: TranscriptStore
    private let defaults: UserDefaults
    private let loginItem: any LoginItemControlling
    private let makeClient: @Sendable (String) -> DeepgramClient

    @ObservationIgnored private var activeJob: (id: TranscriptionJob.ID, task: Task<Void, Never>)?
    @ObservationIgnored private var balanceTask: Task<Void, Never>?
    @ObservationIgnored private var balanceFetchedAt: Date?

    private static let languageKey = "language"
    private static let visibleJobs = 5

    public init(
        secrets: any SecretStore,
        store: TranscriptStore,
        defaults: UserDefaults,
        loginItem: any LoginItemControlling,
        makeClient: @escaping @Sendable (String) -> DeepgramClient
    ) {
        self.secrets = secrets
        self.store = store
        self.defaults = defaults
        self.loginItem = loginItem
        self.makeClient = makeClient

        apiKey = secrets.read().flatMap { $0.isEmpty ? nil : $0 }
        language = defaults.string(forKey: Self.languageKey)
            .flatMap(TranscriptionLanguage.init(rawValue:)) ?? .auto
        launchAtLogin = loginItem.isEnabled
    }

    /// Configurazione reale: Portachiavi, `~/Documenti/Trascrizioni`, API di Deepgram.
    public static func live() -> AppModel {
        let defaults = UserDefaults.standard
        let baseURL = apiBaseURL(from: defaults)
        return AppModel(
            secrets: KeychainStore(
                service: Bundle.main.bundleIdentifier ?? "io.github.bonciarello.Sbobina",
                account: "deepgram-api-key"
            ),
            store: .documents,
            defaults: defaults,
            loginItem: SystemLoginItem(),
            makeClient: { DeepgramClient(apiKey: $0, baseURL: baseURL) }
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
        if case .uploading(let fraction) = active.state { return .uploading(fraction) }
        return .working
    }

    /// Mette in coda i file; quelli non supportati compaiono subito come errore.
    public func enqueue(_ urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }

        for url in files {
            let state: TranscriptionJob.State = if !Media.isSupported(url) {
                .failed("Formato non supportato.")
            } else if !hasAPIKey {
                .failed("Aggiungi la chiave API nelle Impostazioni.")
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
        guard activeJob == nil, let next = jobs.last(where: { $0.state == .queued }) else { return }
        let task = Task { [weak self] in
            await self?.process(next.id, source: next.source)
            self?.activeJob = nil
            self?.startNextJob()
        }
        activeJob = (next.id, task)
    }

    private func process(_ id: TranscriptionJob.ID, source: URL) async {
        guard let apiKey else {
            setState(.failed("Aggiungi la chiave API nelle Impostazioni."), for: id)
            return
        }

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

            // La prima scrittura in Documenti fa comparire la richiesta di permesso
            // di macOS: fuori dal thread principale non blocca l'interfaccia.
            let store = store
            let saved = try await Task.detached {
                try store.save(transcript.text, sourceName: source.lastPathComponent)
            }.value

            setState(.done(saved), for: id)
            refreshBalance(force: true)
        } catch where Self.isCancellation(error) {
            jobs.removeAll { $0.id == id }
            return
        } catch {
            setState(.failed(error.localizedDescription), for: id)
        }

        if let job = jobs.first(where: { $0.id == id }) {
            onJobFinished?(job)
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
        refreshBalance()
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
        screen: Screen = .main
    ) {
        self.jobs = jobs
        self.balance = balance
        self.balanceIssue = balanceIssue
        self.keyCheck = keyCheck
        self.screen = screen
        balanceFetchedAt = .now
    }
}
