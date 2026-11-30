import Foundation
import Observation

/// Impostazioni della revisione del testo: interruttore, stile, servizi con chiave, modello e ordine.
/// Le chiavi stanno nel Portachiavi, il resto nelle preferenze.
@MainActor
@Observable
public final class RevisionSettings {
    public typealias MakeClient = @Sendable (RevisionProvider, _ apiKey: String, _ model: String) -> RevisionClient

    public enum KeyCheck: Equatable, Sendable {
        case idle, checking, valid
        case failed(String)
    }

    public private(set) var isEnabled: Bool
    public private(set) var style: RevisionStyle
    /// Tutti i servizi, nell'ordine in cui vanno provati.
    public private(set) var order: [RevisionProvider]
    public private(set) var keyChecks: [RevisionProvider: KeyCheck] = [:]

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
        for provider in RevisionProvider.allCases {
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
            makeClient: { RevisionClient(provider: $0, apiKey: $1, model: $2, baseURL: baseURL) }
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

    /// I servizi salvati in ordine, più quelli che mancano (per esempio aggiunti in una versione nuova).
    private static func normalizedOrder(_ saved: [RevisionProvider]) -> [RevisionProvider] {
        var seen = Set<RevisionProvider>()
        let unique = saved.filter { seen.insert($0).inserted }
        return unique + RevisionProvider.allCases.filter { !seen.contains($0) }
    }

    // MARK: Stato

    public func hasKey(_ provider: RevisionProvider) -> Bool { keys[provider] != nil }

    public func keyHint(_ provider: RevisionProvider) -> String? {
        keys[provider].map { String($0.suffix(4)) }
    }

    public func model(for provider: RevisionProvider) -> String {
        models[provider] ?? provider.defaultModel
    }

    /// Servizi con una chiave, nell'ordine scelto.
    public var activeProviders: [RevisionProvider] { order.filter(hasKey) }

    /// Revisione accesa ma senza nessuna chiave: va segnalato.
    public var isMissingKeys: Bool { isEnabled && activeProviders.isEmpty }

    /// Il necessario per rileggere un testo adesso, o `nil` se la revisione è spenta o senza chiavi.
    public func makeReviser() -> TextReviser? {
        guard isEnabled else { return nil }
        let steps = activeProviders.compactMap { provider -> RevisionStep? in
            guard let key = keys[provider] else { return nil }
            let client = makeClient(provider, key, model(for: provider))
            return RevisionStep(provider: provider) { try await client.revise($0, style: $1) }
        }
        return steps.isEmpty ? nil : TextReviser(steps: steps, style: style)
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
        guard let key = keys[provider] else { return }
        balanceTasks[provider]?.cancel()
        if case .value? = balances[provider] {
            // Il valore vecchio resta visibile finché arriva quello nuovo.
        } else {
            balances[provider] = .loading
        }
        let client = makeClient(provider, key, model(for: provider))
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
        guard let key = keys[provider] else { return }
        checkTasks[provider]?.cancel()
        keyChecks[provider] = .checking
        let client = makeClient(provider, key, model(for: provider))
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

    // MARK: Anteprime

    /// Imposta uno stato fittizio. Serve solo ad anteprime e generazione delle immagini.
    public func applyPreviewState(
        enabled: Bool,
        style: RevisionStyle = .light,
        order: [RevisionProvider]? = nil,
        keys: [RevisionProvider: String] = [:],
        keyChecks: [RevisionProvider: KeyCheck] = [:],
        balances: [RevisionProvider: BalanceState] = [:]
    ) {
        isEnabled = enabled
        self.style = style
        if let order { self.order = Self.normalizedOrder(order) }
        self.keys = keys
        self.keyChecks = keyChecks
        self.balances = balances
        balancesFetchedAt = .now
    }
}
