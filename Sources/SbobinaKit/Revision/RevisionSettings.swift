import Foundation
import Observation

/// Impostazioni della revisione del testo: interruttore, stile, servizi con chiave, modello e ordine.
/// Le chiavi stanno nel Portachiavi, il resto nelle preferenze. Ollama non ha chiave: si accende,
/// si indica dove risponde e si sceglie uno dei modelli installati.
@MainActor
@Observable
public final class RevisionSettings {
    /// `address` è l'indirizzo scelto dall'utente (solo per Ollama), altrimenti `nil`.
    public typealias MakeClient = @Sendable (RevisionProvider, _ apiKey: String, _ model: String, _ address: URL?) -> RevisionClient

    public enum KeyCheck: Equatable, Sendable {
        case idle, checking, valid
        case failed(String)
    }

    public private(set) var isEnabled: Bool
    public private(set) var style: RevisionStyle
    /// Tutti i servizi, nell'ordine in cui vanno provati.
    public private(set) var order: [RevisionProvider]
    public private(set) var keyChecks: [RevisionProvider: KeyCheck] = [:]

    public enum OllamaStatus: Equatable, Sendable {
        case idle, loading
        case ready([OllamaModel])
        case failed(String)
    }

    /// Ollama in uso per la revisione.
    public private(set) var isOllamaEnabled: Bool
    /// Dove risponde Ollama. Di solito sullo stesso Mac.
    public private(set) var ollamaURL: URL
    /// Modelli installati, letti dall'ultimo controllo.
    public private(set) var ollamaStatus: OllamaStatus = .idle
    @ObservationIgnored private var ollamaTask: Task<Void, Never>?

    public enum BalanceState: Equatable, Sendable {
        case loading
        case value(ProviderBalance)
        case failed(String)
    }

    /// Credito dei servizi che lo comunicano (oggi solo DeepSeek).
    public private(set) var balances: [RevisionProvider: BalanceState] = [:]
    @ObservationIgnored private var balancesFetchedAt: Date?
    /// Solo per le immagini del README: servizio da mostrare già aperto.
    @ObservationIgnored public var previewExpandedProvider: RevisionProvider?
    @ObservationIgnored private var balanceTasks: [RevisionProvider: Task<Void, Never>] = [:]

    private var keys: [RevisionProvider: String] = [:]
    private var models: [RevisionProvider: String]

    private let defaults: UserDefaults
    private let secrets: @Sendable (RevisionProvider) -> any SecretStore
    private let makeClient: MakeClient
    @ObservationIgnored private var checkTasks: [RevisionProvider: Task<Void, Never>] = [:]

    private static let enabledKey = "revisionEnabled"
    private static let styleKey = "revisionStyle"
    private static let orderKey = "revisionOrder"
    private static let modelsKey = "revisionModels"
    private static let ollamaEnabledKey = "revisionOllamaEnabled"
    private static let ollamaURLKey = "revisionOllamaURL"

    public init(
        defaults: UserDefaults,
        secrets: @escaping @Sendable (RevisionProvider) -> any SecretStore,
        makeClient: @escaping MakeClient
    ) {
        self.defaults = defaults
        self.secrets = secrets
        self.makeClient = makeClient

        isEnabled = defaults.bool(forKey: Self.enabledKey)
        style = defaults.string(forKey: Self.styleKey).flatMap(RevisionStyle.init(rawValue:)) ?? .light
        order = Self.normalizedOrder(
            (defaults.stringArray(forKey: Self.orderKey) ?? []).compactMap(RevisionProvider.init(rawValue:))
        )
        let savedModels = defaults.dictionary(forKey: Self.modelsKey) as? [String: String] ?? [:]
        models = Dictionary(uniqueKeysWithValues: savedModels.compactMap { key, value in
            RevisionProvider(rawValue: key).map { ($0, value) }
        })
        isOllamaEnabled = defaults.bool(forKey: Self.ollamaEnabledKey)
        ollamaURL = defaults.string(forKey: Self.ollamaURLKey).flatMap(Self.ollamaURL(from:))
            ?? RevisionProvider.ollama.productionURL
        for provider in RevisionProvider.allCases where !provider.isLocal {
            if let key = secrets(provider).read(), !key.isEmpty { keys[provider] = key }
        }
    }

    /// Configurazione reale: chiavi nel Portachiavi, indirizzi veri dei servizi.
    public static func live(defaults: UserDefaults = .standard) -> RevisionSettings {
        let service = Bundle.main.bundleIdentifier ?? "io.github.bonciarello.Sbobina"
        let baseURL = developmentBaseURL(from: defaults)
        return RevisionSettings(
            defaults: defaults,
            secrets: { KeychainStore(service: service, account: $0.keychainAccount) },
            makeClient: { RevisionClient(provider: $0, apiKey: $1, model: $2, baseURL: $3 ?? baseURL) }
        )
    }

    /// Per provare con un finto server (`defaults write … revisionBaseURL http://127.0.0.1:18767`).
    /// Solo indirizzi locali, così le chiavi non possono finire altrove.
    static func developmentBaseURL(from defaults: UserDefaults) -> URL? {
        guard let raw = defaults.string(forKey: "revisionBaseURL"),
              let url = URL(string: raw),
              let host = url.host(),
              ["localhost", "127.0.0.1"].contains(host)
        else { return nil }
        return url
    }

    /// Accetta anche indirizzi scritti in breve: `localhost:11434`, `192.168.1.20:11434`.
    static func ollamaURL(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host()?.isEmpty == false
        else { return nil }
        return url
    }

    /// I servizi salvati in ordine, più quelli che mancano (per esempio aggiunti in una versione nuova).
    private static func normalizedOrder(_ saved: [RevisionProvider]) -> [RevisionProvider] {
        var seen = Set<RevisionProvider>()
        let unique = saved.filter { seen.insert($0).inserted }
        return unique + RevisionProvider.allCases.filter { !seen.contains($0) }
    }

    // MARK: Stato

    public func hasKey(_ provider: RevisionProvider) -> Bool { keys[provider] != nil }

    /// Pronto a rileggere: con una chiave, oppure Ollama acceso con un modello scelto.
    public func isReady(_ provider: RevisionProvider) -> Bool {
        provider.isLocal ? isOllamaEnabled && !model(for: provider).isEmpty : hasKey(provider)
    }

    public func keyHint(_ provider: RevisionProvider) -> String? {
        keys[provider].map { String($0.suffix(4)) }
    }

    public func model(for provider: RevisionProvider) -> String {
        models[provider] ?? provider.defaultModel
    }

    /// Servizi pronti, nell'ordine scelto.
    public var activeProviders: [RevisionProvider] { order.filter(isReady) }

    /// Revisione accesa ma senza nessun servizio pronto: va segnalato.
    public var isMissingProviders: Bool { isEnabled && activeProviders.isEmpty }

    /// Il necessario per rileggere un testo adesso, o `nil` se la revisione è spenta o senza chiavi.
    public func makeReviser() -> TextReviser? {
        guard isEnabled else { return nil }
        let steps = activeProviders.compactMap { provider -> RevisionStep? in
            guard let client = client(for: provider) else { return nil }
            return RevisionStep(provider: provider) { try await client.revise($0, style: $1) }
        }
        return steps.isEmpty ? nil : TextReviser(steps: steps, style: style)
    }

    private func client(for provider: RevisionProvider) -> RevisionClient? {
        if provider.isLocal {
            return makeClient(provider, "", model(for: provider), ollamaURL)
        }
        guard let key = keys[provider] else { return nil }
        return makeClient(provider, key, model(for: provider), nil)
    }

    // MARK: Saldo

    /// Aggiorna il credito dei servizi con una chiave. Senza `force`, al massimo una volta al minuto.
    public func refreshBalances(force: Bool = false) {
        guard isEnabled else { return }
        if !force, let balancesFetchedAt, Date.now.timeIntervalSince(balancesFetchedAt) < 60 { return }
        balancesFetchedAt = .now
        for provider in activeProviders where provider.reportsBalance {
            loadBalance(for: provider)
        }
    }

    private func loadBalance(for provider: RevisionProvider) {
        guard let client = client(for: provider) else { return }
        balanceTasks[provider]?.cancel()
        if case .value? = balances[provider] {
            // Il valore vecchio resta visibile finché arriva quello nuovo.
        } else {
            balances[provider] = .loading
        }
        balanceTasks[provider] = Task { [weak self] in
            let state: BalanceState
            do {
                state = .value(try await client.balance())
            } catch is CancellationError {
                return
            } catch {
                state = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            self?.balances[provider] = state
        }
    }

    // MARK: Modifiche

    public func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled { refreshBalances(force: true) }
    }

    public func setStyle(_ style: RevisionStyle) {
        self.style = style
        defaults.set(style.rawValue, forKey: Self.styleKey)
    }

    /// Sposta un servizio di una posizione: `-1` più in alto (provato prima), `+1` più in basso.
    public func move(_ provider: RevisionProvider, by offset: Int) {
        guard let index = order.firstIndex(of: provider) else { return }
        let target = index + offset
        guard order.indices.contains(target) else { return }
        order.swapAt(index, target)
        defaults.set(order.map(\.rawValue), forKey: Self.orderKey)
    }

    /// Un modello vuoto torna a quello predefinito.
    public func setModel(_ rawValue: String, for provider: RevisionProvider) {
        let model = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        models[provider] = model.isEmpty || model == provider.defaultModel ? nil : model
        defaults.set(
            Dictionary(uniqueKeysWithValues: models.map { ($0.key.rawValue, $0.value) }),
            forKey: Self.modelsKey
        )
    }

    public func saveKey(_ rawValue: String, for provider: RevisionProvider) {
        let key = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try secrets(provider).save(key)
        } catch {
            keyChecks[provider] = .failed(error.localizedDescription)
            return
        }
        keys[provider] = key
        verifyKey(for: provider)
    }

    public func removeKey(for provider: RevisionProvider) {
        checkTasks[provider]?.cancel()
        try? secrets(provider).delete()
        keys[provider] = nil
        keyChecks[provider] = nil
        balanceTasks[provider]?.cancel()
        balances[provider] = nil
    }

    /// Controllo gratuito: chiede al servizio l'elenco dei modelli.
    public func verifyKey(for provider: RevisionProvider) {
        guard !provider.isLocal, let client = client(for: provider) else { return }
        checkTasks[provider]?.cancel()
        keyChecks[provider] = .checking
        checkTasks[provider] = Task { [weak self] in
            let result: KeyCheck
            do {
                try await client.verifyKey()
                result = .valid
            } catch is CancellationError {
                return
            } catch {
                result = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            self?.keyChecks[provider] = result
            if result == .valid, provider.reportsBalance, self?.isEnabled == true {
                self?.loadBalance(for: provider)
            }
        }
    }

    // MARK: Ollama

    public func setOllamaEnabled(_ enabled: Bool) {
        isOllamaEnabled = enabled
        defaults.set(enabled, forKey: Self.ollamaEnabledKey)
        if enabled { refreshOllamaModels() }
    }

    /// Salva l'indirizzo di Ollama. Vuoto torna a quello predefinito; uno non valido viene ignorato.
    @discardableResult
    public func setOllamaAddress(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = trimmed.isEmpty ? RevisionProvider.ollama.productionURL : Self.ollamaURL(from: trimmed)
        guard let url else { return false }
        ollamaURL = url
        if url == RevisionProvider.ollama.productionURL {
            defaults.removeObject(forKey: Self.ollamaURLKey)
        } else {
            defaults.set(url.absoluteString, forKey: Self.ollamaURLKey)
        }
        refreshOllamaModels()
        return true
    }

    /// Chiede a Ollama i modelli installati. Se non ne è ancora scelto uno, prende il primo.
    public func refreshOllamaModels() {
        ollamaTask?.cancel()
        ollamaStatus = .loading
        let client = makeClient(.ollama, "", model(for: .ollama), ollamaURL)
        ollamaTask = Task { [weak self] in
            let status: OllamaStatus
            do {
                status = .ready(try await client.ollamaModels())
            } catch is CancellationError {
                return
            } catch {
                status = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled, let self else { return }
            ollamaStatus = status
            if case .ready(let models) = status, model(for: .ollama).isEmpty, let first = models.first {
                setModel(first.name, for: .ollama)
            }
        }
    }

    /// Modelli installati, se l'ultimo controllo è riuscito.
    public var ollamaModels: [OllamaModel] {
        if case .ready(let models) = ollamaStatus { return models }
        return []
    }

    // MARK: Anteprime

    /// Imposta uno stato fittizio. Serve solo ad anteprime e generazione delle immagini.
    public func applyPreviewState(
        enabled: Bool,
        style: RevisionStyle = .light,
        order: [RevisionProvider]? = nil,
        keys: [RevisionProvider: String] = [:],
        keyChecks: [RevisionProvider: KeyCheck] = [:],
        balances: [RevisionProvider: BalanceState] = [:],
        ollamaEnabled: Bool = false,
        ollamaModels: [OllamaModel] = [],
        models: [RevisionProvider: String] = [:]
    ) {
        isEnabled = enabled
        self.style = style
        if let order { self.order = Self.normalizedOrder(order) }
        self.keys = keys
        self.keyChecks = keyChecks
        self.balances = balances
        balancesFetchedAt = .now
        isOllamaEnabled = ollamaEnabled
        ollamaStatus = ollamaModels.isEmpty ? .idle : .ready(ollamaModels)
        self.models = models
    }
}
