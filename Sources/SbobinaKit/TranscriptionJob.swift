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
        /// Revisione del testo con l'AI: frazione già riletta e servizio in uso.
        case revising(Double, RevisionProvider)
        /// File di testo salvato.
        case done(URL)
        case failed(String)

        public var isActive: Bool {
            switch self {
            case .preparing, .uploading, .transcribing, .loadingModel, .recognizing, .revising: true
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

    /// Riga in più sotto un file salvato: com'è andata la revisione del testo.
    public enum Note: Equatable, Sendable {
        case info(String)
        case warning(String)
    }

    public let id: UUID
    public let source: URL
    public var state: State
    public var note: Note?

    public init(id: UUID = UUID(), source: URL, state: State = .queued, note: Note? = nil) {
        self.id = id
        self.source = source
        self.state = state
        self.note = note
    }

    public var name: String { source.lastPathComponent }
}
