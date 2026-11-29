import AVFoundation
import UniformTypeIdentifiers

/// File pronto per essere caricato su Deepgram.
public struct PreparedMedia: Equatable, Sendable {
    public let url: URL
    public let contentType: String
    /// Vero se `url` è una copia temporanea da cancellare a fine lavoro.
    public let isTemporary: Bool
}

public enum MediaError: Error, Equatable, LocalizedError {
    case unreadable
    case noAudioTrack
    /// AVFoundation non sa decodificarlo, quindi Whisper locale non può leggerlo.
    case unsupportedLocally

    public var errorDescription: String? {
        switch self {
        case .unreadable: "Impossibile leggere il file."
        case .noAudioTrack: "Il video non contiene audio."
        case .unsupportedLocally: "Whisper locale non legge questo formato: convertilo in M4A o usa Deepgram."
        }
    }
}

public enum Media {
    /// Formati che Deepgram accetta ma che macOS non sempre classifica come audio o video.
    private static let extraExtensions: Set<String> = [
        "ogg", "oga", "opus", "webm", "mkv", "flac", "amr", "wma", "3gp", "mp2",
    ]

    /// Tipi proposti nel pannello di scelta file.
    public static var pickerTypes: [UTType] {
        [.audio, .movie] + extraExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    public static func isSupported(_ url: URL) -> Bool {
        guard !url.hasDirectoryPath else { return false }
        if let type = type(of: url), type.conforms(to: .audiovisualContent) { return true }
        return extraExtensions.contains(url.pathExtension.lowercased())
    }

    /// Dai video estrae la sola traccia audio (M4A): il caricamento è molto più
    /// piccolo e resta lontano dal limite di 2 GB. Gli audio partono così come sono.
    public static func prepare(_ url: URL) async throws -> PreparedMedia {
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw MediaError.unreadable }

        let original = PreparedMedia(url: url, contentType: mimeType(of: url), isTemporary: false)
        guard let type = type(of: url), type.conforms(to: .movie) else { return original }

        // Contenitori che AVFoundation non apre (mkv, webm…) partono come sono:
        // ci pensa Deepgram a decodificarli.
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.load(.tracks), !tracks.isEmpty else { return original }
        guard tracks.contains(where: { $0.mediaType == .audio }) else { throw MediaError.noAudioTrack }
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            return original
        }

        let output = FileManager.default.temporaryDirectory
            .appending(path: "Sbobina-\(UUID().uuidString).m4a")
        do {
            try await export.export(to: output, as: .m4a)
            return PreparedMedia(url: output, contentType: "audio/mp4", isTemporary: true)
        } catch {
            try? FileManager.default.removeItem(at: output)
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            return original
        }
    }

    private static func type(of url: URL) -> UTType? {
        UTType(filenameExtension: url.pathExtension)
    }

    private static func mimeType(of url: URL) -> String {
        type(of: url)?.preferredMIMEType ?? "application/octet-stream"
    }
}
