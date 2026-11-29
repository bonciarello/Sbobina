import Foundation

/// Un file in lavorazione, o appena lavorato.
public struct TranscriptionJob: Identifiable, Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case queued
        /// Estrazione dell'audio dai video.
        case preparing
        /// Frazione caricata, tra 0 e 1.
        case uploading(Double)
        /// Caricamento finito, Deepgram sta elaborando.
        case transcribing
        /// Whisper locale: il modello sta entrando in memoria.
        case loadingModel
        /// Whisper locale: frazione dell'audio già trascritta, tra 0 e 1.
        case recognizing(Double)
        /// File di testo salvato.
        case done(URL)
        case failed(String)

        public var isActive: Bool {
            switch self {
            case .preparing, .uploading, .transcribing, .loadingModel, .recognizing: true
            case .queued, .done, .failed: false
            }
        }

        public var isFinished: Bool {
            switch self {
            case .done, .failed: true
            default: false
            }
        }
    }

    public let id: UUID
    public let source: URL
    public var state: State

    public init(id: UUID = UUID(), source: URL, state: State = .queued) {
        self.id = id
        self.source = source
        self.state = state
    }

    public var name: String { source.lastPathComponent }
}
