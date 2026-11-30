import Foundation
import Observation

/// Controlla le release su GitHub e installa la nuova versione quando l'utente lo chiede.
@MainActor
@Observable
public final class Updater {
    /// Esito dell'ultimo controllo, mostrato nelle impostazioni.
    public enum CheckOutcome: Equatable, Sendable {
        case upToDate(Date)
        case failed(String)
    }

    public typealias FetchLatest = @Sendable () async throws -> AppRelease?

    /// `nil` quando l'app non ha un numero di versione (per esempio durante lo sviluppo).
    public let currentVersion: AppVersion?
    /// Release più recente di quella in uso, se c'è.
    public private(set) var available: AppRelease?
    /// `nil` finché non si installa.
    public private(set) var phase: UpdatePhase?
    /// Perché l'ultima installazione non è riuscita.
    public private(set) var installIssue: String?
    public private(set) var isChecking = false
    public private(set) var lastOutcome: CheckOutcome?

    private let fetchLatest: FetchLatest
    private let installer: any UpdateInstalling
    private let relaunch: @MainActor () -> Void
    private let now: @MainActor () -> Date

    @ObservationIgnored private var lastCheck: Date?
    @ObservationIgnored private var installTask: Task<Void, Never>?
    @ObservationIgnored private var scheduleTask: Task<Void, Never>?

    /// Controllo automatico ogni 6 ore e, all'apertura del popover, se l'ultimo è più vecchio di un'ora.
    static let checkInterval: TimeInterval = 6 * 3600
    static let staleAfter: TimeInterval = 3600

    public init(
        currentVersion: AppVersion?,
        fetchLatest: @escaping FetchLatest,
        installer: any UpdateInstalling,
        relaunch: @escaping @MainActor () -> Void,
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.currentVersion = currentVersion
        self.fetchLatest = fetchLatest
        self.installer = installer
        self.relaunch = relaunch
        self.now = now
    }

    /// Configurazione reale: release di GitHub, app in esecuzione.
    public static func live() -> Updater {
        let feed = ReleaseFeed(baseURL: feedBaseURL(from: .standard))
        return Updater(
            currentVersion: .current,
            fetchLatest: { try await feed.latest() },
            installer: UpdateInstaller.live(),
            relaunch: { AppRelauncher.relaunch() }
        )
    }

    /// Per provare gli aggiornamenti con un finto server
    /// (`defaults write … updatesBaseURL http://127.0.0.1:18766`). Solo indirizzi locali.
    static func feedBaseURL(from defaults: UserDefaults) -> URL {
        guard let raw = defaults.string(forKey: "updatesBaseURL"),
              let url = URL(string: raw),
              let host = url.host(),
              ["localhost", "127.0.0.1"].contains(host)
        else { return ReleaseFeed.productionURL }
        return url
    }

    // MARK: Controllo

    public func startAutomaticChecks() {
        guard scheduleTask == nil else { return }
        scheduleTask = Task { [weak self] in
            // Un attimo di respiro dopo il login, quando la rete può non essere ancora pronta.
            try? await Task.sleep(for: .seconds(10))
            while !Task.isCancelled {
                await self?.check(userInitiated: false)
                try? await Task.sleep(for: .seconds(Self.checkInterval))
            }
        }
    }

    /// Da chiamare all'apertura del popover.
    public func checkIfStale() {
        if let lastCheck, now().timeIntervalSince(lastCheck) < Self.staleAfter { return }
        Task { await check(userInitiated: false) }
    }

    /// Controllo chiesto dall'utente: un eventuale errore viene mostrato.
    public func checkNow() {
        Task { await check(userInitiated: true) }
    }

    func check(userInitiated: Bool) async {
        guard !isChecking, phase == nil, let currentVersion else { return }
        isChecking = true
        lastCheck = now()
        defer { isChecking = false }

        do {
            let release = try await fetchLatest()
            if let release, release.version > currentVersion {
                if release != available { installIssue = nil }
                available = release
                lastOutcome = nil
            } else {
                available = nil
                lastOutcome = .upToDate(now())
            }
        } catch {
            // I controlli automatici falliscono in silenzio: senza rete non c'è niente da segnalare.
            if userInitiated { lastOutcome = .failed(error.localizedDescription) }
        }
    }

    // MARK: Installazione

    public func install() {
        guard let release = available, phase == nil else { return }
        installIssue = nil
        phase = .downloading(0)

        let installer = installer
        installTask = Task { [weak self] in
            let result: Result<Void, any Error>
            do {
                try await installer.install(release) { phase in
                    Task { @MainActor in self?.progressed(to: phase) }
                }
                result = .success(())
            } catch {
                result = .failure(error)
            }
            self?.installFinished(result)
        }
    }

    public func cancelInstall() {
        installTask?.cancel()
    }

    private func progressed(to newPhase: UpdatePhase) {
        // Gli aggiornamenti arrivano da un'altra coda: si ignorano quelli tardivi o fuori ordine.
        guard installTask != nil, phase != .installing else { return }
        if case .downloading(let fraction) = newPhase,
           case .downloading(let current)? = phase,
           fraction <= current { return }
        phase = newPhase
    }

    private func installFinished(_ result: Result<Void, any Error>) {
        installTask = nil
        switch result {
        case .success:
            phase = .installing
            relaunch()
        case .failure(let error):
            phase = nil
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled { installIssue = error.localizedDescription }
        }
    }

    // MARK: Anteprime

    /// Imposta uno stato fittizio. Serve solo ad anteprime e generazione delle immagini.
    public func applyPreviewState(
        available: AppRelease? = nil,
        phase: UpdatePhase? = nil,
        installIssue: String? = nil,
        lastOutcome: CheckOutcome? = nil
    ) {
        self.available = available
        self.phase = phase
        self.installIssue = installIssue
        self.lastOutcome = lastOutcome
    }
}
