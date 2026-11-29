import CryptoKit
import Foundation

/// Cartella dei modelli Whisper scaricati.
public struct WhisperModelStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/Sbobina/Modelli`
    public static var applicationSupport: WhisperModelStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return WhisperModelStore(
            directory: support.appending(path: "Sbobina/Modelli", directoryHint: .isDirectory)
        )
    }

    public func url(for model: WhisperModel) -> URL {
        directory.appending(path: model.fileName)
    }

    /// Un modello conta come installato solo se il file ha la dimensione giusta.
    public func isInstalled(_ model: WhisperModel) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url(for: model).path)
        return (attributes?[.size] as? NSNumber)?.int64Value == model.byteCount
    }

    public func installedModels() -> Set<WhisperModel> {
        Set(WhisperModel.allCases.filter(isInstalled))
    }

    public func delete(_ model: WhisperModel) throws {
        let file = url(for: model)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    /// Spazio libero sul disco che ospita la cartella dei modelli.
    func availableCapacity() -> Int64? {
        var probe = directory
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
            probe.deleteLastPathComponent()
        }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Mette al suo posto un file già scaricato e verificato.
    func install(_ downloaded: URL, as model: WhisperModel) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = url(for: model)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: downloaded, to: destination)
    }
}

// MARK: - Download

public enum ModelDownloadError: Error, Equatable, LocalizedError {
    case notEnoughSpace(needed: Int64)
    case server(status: Int)
    case corrupted

    public var errorDescription: String? {
        switch self {
        case .notEnoughSpace(let needed):
            "Spazio insufficiente: servono \(needed.formatted(.byteCount(style: .file))) liberi."
        case .server(let status):
            "Download non riuscito (errore \(status)). Riprova più tardi."
        case .corrupted:
            "Il file scaricato è danneggiato. Riprova."
        }
    }
}

public enum ModelDownloadPhase: Equatable, Sendable {
    /// Frazione scaricata, tra 0 e 1.
    case downloading(Double)
    /// Controllo dell'impronta SHA-256.
    case verifying
}

/// Scarica un modello, ne controlla l'impronta e lo installa.
public struct WhisperModelDownloader: Sendable {
    private let baseURL: URL
    private let configuration: URLSessionConfiguration

    public init(
        baseURL: URL = WhisperModel.productionBaseURL,
        configuration: URLSessionConfiguration = .default
    ) {
        self.baseURL = baseURL
        self.configuration = configuration
    }

    public func download(
        _ model: WhisperModel,
        into store: WhisperModelStore,
        onPhase: @escaping @Sendable (ModelDownloadPhase) -> Void
    ) async throws {
        // Margine per non riempire il disco fino all'ultimo byte.
        let needed = model.byteCount + 200_000_000
        if let available = store.availableCapacity(), available < needed {
            throw ModelDownloadError.notEnoughSpace(needed: needed)
        }

        let file = try await FileDownload.run(
            from: model.downloadURL(base: baseURL),
            configuration: configuration,
            expectedBytes: model.byteCount,
            onProgress: { onPhase(.downloading($0)) }
        )
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()

        onPhase(.verifying)
        let digest = try await Task.detached(priority: .utility) { try Self.sha256(of: file) }.value
        guard digest == model.sha256 else { throw ModelDownloadError.corrupted }
        try Task.checkCancellation()

        try store.install(file, as: model)
    }

    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 8 * 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Un download su file con avanzamento e annullamento.
/// Il file restituito è temporaneo: tocca al chiamante spostarlo o cancellarlo.
enum FileDownload {
    static func run(
        from url: URL,
        configuration: URLSessionConfiguration,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let delegate = Delegate(expectedBytes: expectedBytes, onProgress: onProgress)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        let task = session.downloadTask(with: request)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                delegate.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private final class Delegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        let expectedBytes: Int64
        let onProgress: @Sendable (Double) -> Void
        // Toccati solo dalla coda del delegato, dopo che `continuation` è impostata.
        var continuation: CheckedContinuation<URL, any Error>?
        private var result: Result<URL, any Error>?

        init(expectedBytes: Int64, onProgress: @escaping @Sendable (Double) -> Void) {
            self.expectedBytes = expectedBytes
            self.onProgress = onProgress
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didWriteData bytesWritten: Int64,
            totalBytesWritten: Int64,
            totalBytesExpectedToWrite: Int64
        ) {
            let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedBytes
            guard total > 0 else { return }
            onProgress(min(1, Double(totalBytesWritten) / Double(total)))
        }

        func urlSession(
            _ session: URLSession,
            downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                result = .failure(ModelDownloadError.server(status: http.statusCode))
                return
            }
            // Il file in `location` sparisce appena questo metodo ritorna.
            let kept = FileManager.default.temporaryDirectory
                .appending(path: "Sbobina-modello-\(UUID().uuidString).part")
            result = Result { try FileManager.default.moveItem(at: location, to: kept); return kept }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let outcome: Result<URL, any Error> = if let error {
                (error as? URLError)?.code == .cancelled ? .failure(CancellationError()) : .failure(error)
            } else {
                result ?? .failure(ModelDownloadError.corrupted)
            }
            if case .failure = outcome, case .success(let file)? = result {
                try? FileManager.default.removeItem(at: file)
            }
            continuation?.resume(with: outcome)
            continuation = nil
        }
    }
}
