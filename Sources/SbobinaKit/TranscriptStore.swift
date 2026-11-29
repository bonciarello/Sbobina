import Foundation

/// Scrive le trascrizioni come file di testo in una cartella.
public struct TranscriptStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Documenti/Trascrizioni`
    public static var documents: TranscriptStore {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return TranscriptStore(
            directory: documents.appending(path: "Trascrizioni", directoryHint: .isDirectory)
        )
    }

    /// Crea la cartella se manca e la restituisce.
    @discardableResult
    public func ensureDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Salva il testo come `<nome del file sorgente>.txt`.
    /// Se il nome esiste già aggiunge un numero, come fa il Finder.
    @discardableResult
    public func save(_ text: String, sourceName: String) throws -> URL {
        try ensureDirectory()
        let destination = availableURL(baseName: Self.baseName(for: sourceName))
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        try body.write(to: destination, atomically: true, encoding: .utf8)
        return destination
    }

    private func availableURL(baseName: String) -> URL {
        var candidate = directory.appending(path: "\(baseName).txt")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appending(path: "\(baseName) \(counter).txt")
            counter += 1
        }
        return candidate
    }

    static func baseName(for sourceName: String) -> String {
        let stem = (sourceName as NSString).deletingPathExtension
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            // Un nome che inizia con il punto darebbe un file nascosto.
            .drop { $0 == "." }
        return stem.isEmpty ? "Trascrizione" : String(stem)
    }
}
