import Foundation
import Synchronization
import whisper

/// Fasi di una trascrizione locale, per l'interfaccia.
public enum LocalTranscriptionPhase: Equatable, Sendable {
    /// Lettura e conversione dell'audio.
    case decoding
    /// Caricamento del modello in memoria.
    case loadingModel
    /// Frazione dell'audio già trascritta, tra 0 e 1.
    case transcribing(Double)
}

/// Trascrive un file sul Mac.
public protocol LocalTranscriber: Sendable {
    func transcribe(
        fileURL: URL,
        modelURL: URL,
        language: TranscriptionLanguage,
        onPhase: @escaping @Sendable (LocalTranscriptionPhase) -> Void
    ) async throws -> Transcript

    /// Libera la memoria occupata dal modello.
    func unload()
}

public enum WhisperError: Error, Equatable, LocalizedError {
    case modelNotLoaded
    case failed(code: Int32)
    case noSpeech

    public var errorDescription: String? {
        switch self {
        case .modelNotLoaded: "Impossibile caricare il modello Whisper. Prova a scaricarlo di nuovo."
        case .failed(let code): "Whisper non è riuscito a trascrivere il file (errore \(code))."
        case .noSpeech: "Nessun parlato rilevato nel file."
        }
    }
}

/// whisper.cpp con accelerazione Metal.
///
/// Il contesto di whisper.cpp non è thread-safe: lo tocca solo `queue`, una coda seriale
/// fuori dal pool di Swift Concurrency, perché `whisper_full` blocca per minuti.
public final class WhisperEngine: LocalTranscriber, @unchecked Sendable {
    private let queue = DispatchQueue(label: "io.github.bonciarello.Sbobina.whisper", qos: .userInitiated)
    private var context: OpaquePointer?
    private var loadedModel: URL?

    public init() {
        // whisper.cpp scrive molto su stderr: all'app non serve.
        whisper_log_set({ _, _, _ in }, nil)
    }

    deinit {
        if let context { whisper_free(context) }
    }

    public func transcribe(
        fileURL: URL,
        modelURL: URL,
        language: TranscriptionLanguage,
        onPhase: @escaping @Sendable (LocalTranscriptionPhase) -> Void
    ) async throws -> Transcript {
        onPhase(.decoding)
        let samples = try await AudioDecoder.decode(fileURL)
        try Task.checkCancellation()
        guard samples.count > AudioDecoder.sampleRate / 10 else { throw WhisperError.noSpeech }

        let abort = AbortFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result {
                        try self.run(samples, modelURL: modelURL, language: language, abort: abort, onPhase: onPhase)
                    })
                }
            }
        } onCancel: {
            abort.cancel()
        }
    }

    public func unload() {
        queue.async {
            if let context = self.context { whisper_free(context) }
            self.context = nil
            self.loadedModel = nil
        }
    }

    // MARK: Sulla coda di whisper

    private func run(
        _ samples: [Float],
        modelURL: URL,
        language: TranscriptionLanguage,
        abort: AbortFlag,
        onPhase: @escaping @Sendable (LocalTranscriptionPhase) -> Void
    ) throws -> Transcript {
        if abort.isCancelled { throw CancellationError() }
        let context = try loadContext(modelURL, onPhase: onPhase)
        if abort.isCancelled { throw CancellationError() }
        onPhase(.transcribing(0))

        let progress = ProgressBox(onPhase)
        var params = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH)
        params.beam_search.beam_size = 5
        params.n_threads = Int32(min(8, max(1, ProcessInfo.processInfo.activeProcessorCount - 2)))
        params.print_progress = false
        params.print_realtime = false
        params.print_special = false
        params.print_timestamps = false
        params.translate = false
        params.no_context = true
        params.suppress_nst = true
        params.detect_language = false

        params.progress_callback = { _, _, percent, userData in
            guard let userData else { return }
            Unmanaged<ProgressBox>.fromOpaque(userData).takeUnretainedValue().report(percent)
        }
        params.progress_callback_user_data = Unmanaged.passUnretained(progress).toOpaque()
        params.abort_callback = { userData in
            guard let userData else { return false }
            return Unmanaged<AbortFlag>.fromOpaque(userData).takeUnretainedValue().isCancelled
        }
        params.abort_callback_user_data = Unmanaged.passUnretained(abort).toOpaque()

        let code = withExtendedLifetime((progress, abort)) {
            language.whisperCode.withCString { code in
                params.language = code
                return samples.withUnsafeBufferPointer { buffer in
                    whisper_full(context, params, buffer.baseAddress, Int32(buffer.count))
                }
            }
        }
        if abort.isCancelled { throw CancellationError() }
        guard code == 0 else { throw WhisperError.failed(code: code) }

        let segments = (0..<whisper_full_n_segments(context)).map { index in
            Segment(
                start: TimeInterval(whisper_full_get_segment_t0(context, index)) / 100,
                end: TimeInterval(whisper_full_get_segment_t1(context, index)) / 100,
                text: String(cString: whisper_full_get_segment_text(context, index))
            )
        }
        let text = Self.paragraphs(from: segments)
        guard !text.isEmpty else { throw WhisperError.noSpeech }

        let languageID = whisper_full_lang_id(context)
        return Transcript(
            text: text,
            duration: Double(samples.count) / Double(AudioDecoder.sampleRate),
            detectedLanguage: languageID >= 0 ? whisper_lang_str(languageID).map { String(cString: $0) } : nil
        )
    }

    private func loadContext(
        _ modelURL: URL,
        onPhase: @Sendable (LocalTranscriptionPhase) -> Void
    ) throws -> OpaquePointer {
        if let context, loadedModel == modelURL { return context }
        if let context { whisper_free(context) }
        context = nil
        loadedModel = nil

        onPhase(.loadingModel)
        var params = whisper_context_default_params()
        params.use_gpu = true
        params.flash_attn = true
        guard let loaded = whisper_init_from_file_with_params(modelURL.path, params) else {
            throw WhisperError.modelNotLoaded
        }
        context = loaded
        loadedModel = modelURL
        return loaded
    }

    // MARK: Testo

    struct Segment: Equatable {
        var start: TimeInterval
        var end: TimeInterval
        var text: String
    }

    /// Unisce i segmenti di Whisper in paragrafi. Va a capo dopo una pausa lunga,
    /// oppure a fine frase quando il paragrafo è già lungo.
    static func paragraphs(from segments: [Segment]) -> String {
        var paragraphs: [String] = []
        var current = ""
        var previousEnd: TimeInterval?

        for segment in segments {
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !isNoise(text) else { continue }

            let pause = previousEnd.map { segment.start - $0 } ?? 0
            let endsSentence = current.last.map { ".?!…".contains($0) } ?? false
            if !current.isEmpty, pause >= 2 || (current.count >= 600 && endsSentence) {
                paragraphs.append(current)
                current = ""
            }
            current += current.isEmpty ? text : " " + text
            previousEnd = segment.end
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.joined(separator: "\n\n")
    }

    /// Etichette come `[Musica]`, `(applausi)` o `[BLANK_AUDIO]`, che non sono parlato.
    private static func isNoise(_ text: String) -> Bool {
        (text.hasPrefix("[") && text.hasSuffix("]")) || (text.hasPrefix("(") && text.hasSuffix(")"))
    }
}

// MARK: - Ponti verso le callback C

private final class AbortFlag: Sendable {
    private let flag = Atomic<Bool>(false)

    var isCancelled: Bool { flag.load(ordering: .relaxed) }

    func cancel() {
        flag.store(true, ordering: .relaxed)
    }
}

private final class ProgressBox: @unchecked Sendable {
    private let handler: @Sendable (LocalTranscriptionPhase) -> Void
    // Toccato solo dalla coda di whisper.
    private var last: Int32 = -1

    init(_ handler: @escaping @Sendable (LocalTranscriptionPhase) -> Void) {
        self.handler = handler
    }

    func report(_ percent: Int32) {
        guard percent > last else { return }
        last = percent
        handler(.transcribing(min(1, Double(percent) / 100)))
    }
}

extension TranscriptionLanguage {
    /// Codice per whisper.cpp: `auto` lascia riconoscere la lingua al modello.
    var whisperCode: String {
        self == .auto ? "auto" : rawValue
    }
}
