import AVFoundation
import Foundation
import Testing
@testable import SbobinaKit

@Suite("Salvataggio delle trascrizioni")
struct TranscriptStoreTests {
    @Test("Crea la cartella e salva con il nome del file sorgente")
    func savesNextToSourceName() throws {
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TranscriptStore(directory: root.appending(path: "Trascrizioni"))

        let file = try store.save("  Ciao.\n\n", sourceName: "Intervista Marta.mp3")

        #expect(file.lastPathComponent == "Intervista Marta.txt")
        #expect(file.deletingLastPathComponent().lastPathComponent == "Trascrizioni")
        #expect(try String(contentsOf: file, encoding: .utf8) == "Ciao.\n")
    }

    @Test("Non sovrascrive: aggiunge un numero come il Finder")
    func neverOverwrites() throws {
        let root = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TranscriptStore(directory: root)

        let names = try (1...3).map { try store.save("Testo \($0)", sourceName: "lezione.mp4").lastPathComponent }

        #expect(names == ["lezione.txt", "lezione 2.txt", "lezione 3.txt"])
        #expect(try String(contentsOf: root.appending(path: "lezione.txt"), encoding: .utf8) == "Testo 1\n")
    }

    @Test("Ripulisce i nomi che il file system non accetta")
    func baseNames() {
        #expect(TranscriptStore.baseName(for: "a/b:c.wav") == "a-b-c")
        #expect(TranscriptStore.baseName(for: ".nascosto.mp3") == "nascosto")
        #expect(TranscriptStore.baseName(for: "") == "Trascrizione")
        #expect(TranscriptStore.baseName(for: "archivio.tar.mp3") == "archivio.tar")
    }

    @Test("La cartella predefinita è Documenti/Trascrizioni")
    func defaultDirectory() {
        let path = TranscriptStore.documents.directory.path
        #expect(path.hasSuffix("/Documents/Trascrizioni"))
    }
}

@Suite("Riconoscimento e preparazione dei file")
struct MediaTests {
    @Test("Accetta audio e video", arguments: ["a.mp3", "a.m4a", "a.wav", "a.mp4", "a.MOV", "a.ogg", "a.webm", "a.flac", "a.mkv"])
    func supported(name: String) {
        #expect(Media.isSupported(URL(fileURLWithPath: "/tmp/\(name)")))
    }

    @Test("Rifiuta il resto", arguments: ["a.pdf", "a.txt", "a.png", "senza-estensione", "a.zip"])
    func unsupported(name: String) {
        #expect(!Media.isSupported(URL(fileURLWithPath: "/tmp/\(name)")))
    }

    @Test("Rifiuta le cartelle anche se il nome sembra un audio")
    func directory() {
        #expect(!Media.isSupported(URL(fileURLWithPath: "/tmp/cartella.mp3", isDirectory: true)))
    }

    @Test("Un audio parte così com'è")
    func audioIsUploadedAsIs() async throws {
        let directory = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appending(path: "voce.wav")
        try Fixtures.writeWAV(to: audio)

        let media = try await Media.prepare(audio)

        #expect(media.url == audio)
        #expect(!media.isTemporary)
        #expect(media.contentType.hasPrefix("audio/"))
    }

    @Test("Da un filmato estrae solo l'audio in un file temporaneo")
    func movieAudioIsExtracted() async throws {
        let directory = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appending(path: "voce.wav")
        try Fixtures.writeWAV(to: audio)

        // Un .mov con la sola traccia audio basta a esercitare il percorso dei video.
        let movie = directory.appending(path: "filmato.mov")
        let export = try #require(AVAssetExportSession(
            asset: AVURLAsset(url: audio),
            presetName: AVAssetExportPresetPassthrough
        ))
        try await export.export(to: movie, as: .mov)

        let media = try await Media.prepare(movie)
        defer { try? FileManager.default.removeItem(at: media.url) }

        #expect(media.isTemporary)
        #expect(media.url != movie)
        #expect(media.url.pathExtension == "m4a")
        #expect(media.contentType == "audio/mp4")
        let tracks = try await AVURLAsset(url: media.url).loadTracks(withMediaType: .audio)
        #expect(tracks.count == 1)
    }

    @Test("Un file che non esiste è un errore chiaro")
    func missingFile() async {
        await #expect(throws: MediaError.unreadable) {
            try await Media.prepare(URL(fileURLWithPath: "/tmp/non-esiste-\(UUID().uuidString).mp3"))
        }
    }
}

@Suite("Portachiavi")
struct KeychainStoreTests {
    @Test("Salva, aggiorna, legge e cancella")
    func roundTrip() throws {
        let store = KeychainStore(service: "io.github.bonciarello.Sbobina.tests.\(UUID().uuidString)", account: "chiave")
        defer { try? store.delete() }

        #expect(store.read() == nil)
        try store.save("prima")
        #expect(store.read() == "prima")
        try store.save("seconda")
        #expect(store.read() == "seconda")
        try store.delete()
        #expect(store.read() == nil)
        // Cancellare una chiave che non c'è non è un errore.
        try store.delete()
    }
}
