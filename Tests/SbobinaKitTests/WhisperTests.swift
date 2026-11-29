import AVFoundation
import Foundation
import Testing
@testable import SbobinaKit

@Suite("Whisper locale")
struct WhisperTests {
    // MARK: Paragrafi

    private func segment(_ start: Double, _ end: Double, _ text: String) -> WhisperEngine.Segment {
        WhisperEngine.Segment(start: start, end: end, text: text)
    }

    @Test("I segmenti vicini formano un solo paragrafo")
    func joinsSegments() {
        let text = WhisperEngine.paragraphs(from: [
            segment(0, 2, " Buongiorno a tutti."),
            segment(2.2, 5, " Oggi parliamo di Whisper."),
        ])
        #expect(text == "Buongiorno a tutti. Oggi parliamo di Whisper.")
    }

    @Test("Una pausa lunga apre un nuovo paragrafo")
    func breaksOnPauses() {
        let text = WhisperEngine.paragraphs(from: [
            segment(0, 2, " Prima parte."),
            segment(5, 7, " Seconda parte."),
        ])
        #expect(text == "Prima parte.\n\nSeconda parte.")
    }

    @Test("Un paragrafo troppo lungo va a capo a fine frase")
    func breaksLongParagraphs() {
        let long = String(repeating: "parola ", count: 100) + "fine."
        let text = WhisperEngine.paragraphs(from: [
            segment(0, 30, long),
            segment(30, 31, "Ancora"),
            segment(31, 32, "testo."),
        ])
        #expect(text == long + "\n\nAncora testo.")
    }

    @Test("Le etichette di rumore non finiscono nel testo")
    func dropsNoise() {
        let text = WhisperEngine.paragraphs(from: [
            segment(0, 1, " [Musica]"),
            segment(1, 2, " Ciao."),
            segment(2, 3, " (applausi)"),
            segment(3, 4, " [BLANK_AUDIO]"),
        ])
        #expect(text == "Ciao.")
    }

    // MARK: Audio

    @Test("Converte l'audio in mono a 16 kHz")
    func decodesToWhisperFormat() async throws {
        let directory = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appending(path: "voce.wav")
        try Fixtures.writeWAV(to: audio)

        let samples = try await AudioDecoder.decode(audio)

        // Un secondo a 8 kHz diventa un secondo a 16 kHz.
        #expect(abs(samples.count - 16_000) < 200)
        #expect(samples.allSatisfy { $0 == 0 })
    }

    @Test("Un formato che AVFoundation non legge è un errore chiaro")
    func unsupportedLocally() async throws {
        let directory = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "finto.mkv")
        try Data("non è un video".utf8).write(to: file)

        await #expect(throws: MediaError.unsupportedLocally) {
            try await AudioDecoder.decode(file)
        }
    }

    // MARK: Modelli

    @Test("I quattro livelli puntano a file diversi di whisper.cpp")
    func modelCatalog() {
        let files = Set(WhisperModel.allCases.map(\.fileName))
        #expect(files.count == WhisperModel.allCases.count)
        #expect(WhisperModel.allCases.allSatisfy { $0.sha256.count == 64 && $0.byteCount > 0 })
        #expect(WhisperModel.accurata.downloadURL().absoluteString.hasPrefix(
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/"
        ))
        #expect(WhisperModel.accurata.downloadURL().lastPathComponent == "ggml-large-v3-turbo-q8_0.bin")
    }

    @Test("Un modello conta come installato solo se il file è completo")
    func installedMeansComplete() throws {
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WhisperModelStore(directory: root)
        #expect(store.installedModels().isEmpty)

        // Un file troncato, per esempio da un download interrotto.
        try Data(count: 1000).write(to: store.url(for: .rapida))
        #expect(!store.isInstalled(.rapida))

        try store.delete(.rapida)
        #expect(!FileManager.default.fileExists(atPath: store.url(for: .rapida).path))
        // Cancellare un modello che non c'è non è un errore.
        try store.delete(.rapida)
    }

    @Test("Il download scarica il file e ne riporta l'avanzamento")
    func downloadsFile() async throws {
        let body = String(repeating: "modello ", count: 4096)
        let server = StubProtocol.server { _ in (200, body) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let fractions = Fractions()

        let file = try await FileDownload.run(
            from: server.baseURL.appending(path: "ggml-base.bin"),
            configuration: configuration,
            expectedBytes: Int64(body.utf8.count),
            onProgress: { fractions.append($0) }
        )
        defer { try? FileManager.default.removeItem(at: file) }

        #expect(try String(contentsOf: file, encoding: .utf8) == body)
        #expect(try WhisperModelDownloader.sha256(of: file).count == 64)
        #expect(fractions.values.last == 1)
    }

    @Test("Una risposta d'errore del server non diventa un modello")
    func downloadFailsOnServerError() async throws {
        let server = StubProtocol.server { _ in (404, "Not found") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WhisperModelStore(directory: root)

        await #expect(throws: ModelDownloadError.server(status: 404)) {
            try await WhisperModelDownloader(baseURL: server.baseURL, configuration: configuration)
                .download(.rapida, into: store) { _ in }
        }
        #expect(store.installedModels().isEmpty)
    }

    @Test("Un file con l'impronta sbagliata viene scartato")
    func downloadRejectsCorruptedFiles() async throws {
        let server = StubProtocol.server { _ in (200, "non è il modello vero") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WhisperModelStore(directory: root)

        await #expect(throws: ModelDownloadError.corrupted) {
            try await WhisperModelDownloader(baseURL: server.baseURL, configuration: configuration)
                .download(.rapida, into: store) { _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: store.url(for: .rapida).path))
    }

    /// Gira solo con `SBOBINA_TEST_DOWNLOAD=1`: scarica davvero il modello più piccolo (148 MB).
    @Test(
        "Scarica davvero un modello da Hugging Face e lo verifica",
        .enabled(if: ProcessInfo.processInfo.environment["SBOBINA_TEST_DOWNLOAD"] == "1")
    )
    func realDownload() async throws {
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = WhisperModelStore(directory: root.appending(path: "Modelli"))
        let phases = Collector<ModelDownloadPhase>()

        try await WhisperModelDownloader().download(.rapida, into: store) { phases.append($0) }

        #expect(store.installedModels() == [.rapida])
        #expect(phases.values.contains(.verifying))
        #expect(phases.values.contains(.downloading(1)))
    }

    // MARK: Trascrizione vera

    /// Gira solo se `SBOBINA_WHISPER_MODEL` punta a un modello ggml e
    /// `SBOBINA_WHISPER_AUDIO` a un file con del parlato.
    @Test(
        "Trascrive davvero un file con un modello scaricato",
        .enabled(if: ProcessInfo.processInfo.environment["SBOBINA_WHISPER_MODEL"] != nil)
    )
    func realTranscription() async throws {
        let environment = ProcessInfo.processInfo.environment
        let model = URL(fileURLWithPath: try #require(environment["SBOBINA_WHISPER_MODEL"]))
        let audio = URL(fileURLWithPath: try #require(environment["SBOBINA_WHISPER_AUDIO"]))
        let phases = Phases()

        let engine = WhisperEngine()
        let start = Date.now
        let transcript = try await engine.transcribe(fileURL: audio, modelURL: model, language: .auto) {
            phases.append($0)
        }
        print("Whisper (\(Date.now.timeIntervalSince(start).formatted()) s): \(transcript.text)")

        #expect(!transcript.text.isEmpty)
        #expect(phases.values.first == .decoding)
        #expect(phases.values.contains(.loadingModel))
        #expect(phases.values.last == .transcribing(1))
        if let expected = environment["SBOBINA_WHISPER_EXPECT"] {
            #expect(transcript.text.localizedCaseInsensitiveContains(expected))
        }
    }
}

/// Raccoglie i valori ricevuti da una callback chiamata su un'altra coda.
final class Collector<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Value] = []

    var values: [Value] { lock.withLock { storage } }

    func append(_ value: Value) {
        lock.withLock { storage.append(value) }
    }
}

typealias Fractions = Collector<Double>
typealias Phases = Collector<LocalTranscriptionPhase>
