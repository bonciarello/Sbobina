// Genera le immagini del README disegnando le viste reali dell'app con dati di esempio.
// Uso: swift run Snapshots [cartella di destinazione]

import AppKit
import SbobinaKit
import SwiftUI

let outputDirectory = URL(
    fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/screenshots",
    isDirectory: true
)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

// MARK: Stati di esempio

@MainActor
func makeModel(hasKey: Bool = true) -> AppModel {
    let defaults = UserDefaults(suiteName: "sbobina.snapshots.\(UUID().uuidString)")!
    return AppModel(
        secrets: InMemorySecretStore(hasKey ? "esempio-di-chiave-3f9a" : nil),
        store: TranscriptStore(directory: URL(fileURLWithPath: "/tmp/Trascrizioni")),
        defaults: defaults,
        loginItem: FakeLoginItem(isEnabled: true),
        makeClient: { DeepgramClient(apiKey: $0) },
        models: WhisperModelStore(directory: URL(fileURLWithPath: "/tmp/Sbobina-snapshots-modelli")),
        whisper: WhisperEngine(),
        downloadModel: { _, _, _ in },
        revision: RevisionSettings(
            defaults: defaults,
            secrets: { _ in InMemorySecretStore(nil) },
            makeClient: { RevisionClient(provider: $0, apiKey: $1, model: $2, baseURL: $3) }
        )
    )
}

struct NoInstaller: UpdateInstalling {
    func install(_ release: AppRelease, onPhase: @escaping @Sendable (UpdatePhase) -> Void) async throws {}
}

@MainActor
func makeUpdater(available: Bool = false) -> Updater {
    let updater = Updater(
        currentVersion: AppVersion("1.1.0"),
        fetchLatest: { nil },
        installer: NoInstaller(),
        relaunch: {}
    )
    if available {
        updater.applyPreviewState(available: AppRelease(
            version: AppVersion("1.2.0")!,
            pageURL: URL(string: "https://github.com/bonciarello/Sbobina/releases/tag/v1.2.0")!,
            archiveURL: URL(string: "https://github.com/bonciarello/Sbobina/releases/download/v1.2.0/Sbobina-1.2.0.zip")!,
            archiveSize: 4_400_000,
            sha256: nil,
            checksumURL: nil
        ))
    } else {
        // Le 10:30 di oggi, così l'immagine non cambia a ogni rigenerazione.
        let checked = Calendar.current.date(bySettingHour: 10, minute: 30, second: 0, of: .now)!
        updater.applyPreviewState(lastOutcome: .upToDate(checked))
    }
    return updater
}

func source(_ name: String) -> URL {
    URL(fileURLWithPath: "/Users/esempio/Downloads/\(name)")
}

func saved(_ name: String) -> URL {
    URL(fileURLWithPath: "/Users/esempio/Documents/Trascrizioni/\(name)")
}

let balance = Balance(amount: 187.42, units: "usd")

let scenes: [(name: String, model: AppModel, updater: Updater)] = [
    ("principale", {
        let model = makeModel()
        model.applyPreviewState(balance: balance)
        return model
    }(), makeUpdater()),
    ("in-corso", {
        let model = makeModel()
        model.applyPreviewState(
            jobs: [
                TranscriptionJob(source: source("Riunione di progetto.m4a"), state: .queued),
                TranscriptionJob(source: source("Lezione 12 - Diritto privato.mp4"), state: .uploading(0.62)),
                TranscriptionJob(source: source("Intervista Marta.mp3"), state: .done(saved("Intervista Marta.txt"))),
            ],
            balance: balance
        )
        return model
    }(), makeUpdater()),
    ("completata", {
        let model = makeModel()
        model.applyPreviewState(
            jobs: [
                TranscriptionJob(source: source("Lezione 12 - Diritto privato.mp4"), state: .done(saved("Lezione 12 - Diritto privato.txt"))),
                TranscriptionJob(source: source("Appunti.pdf"), state: .failed("Formato non supportato.")),
                TranscriptionJob(source: source("Intervista Marta.mp3"), state: .done(saved("Intervista Marta.txt"))),
            ],
            balance: Balance(amount: 187.13, units: "usd")
        )
        return model
    }(), makeUpdater()),
    ("primo-avvio", makeModel(hasKey: false), makeUpdater()),
    ("impostazioni", {
        let model = makeModel()
        model.applyPreviewState(balance: balance, keyCheck: .valid, screen: .settings)
        return model
    }(), makeUpdater()),
    ("whisper", {
        let model = makeModel()
        model.applyPreviewState(
            jobs: [
                TranscriptionJob(source: source("Riunione di progetto.m4a"), state: .queued),
                TranscriptionJob(source: source("Lezione 13 - Diritto privato.mp4"), state: .recognizing(0.38)),
                TranscriptionJob(source: source("Lezione 12 - Diritto privato.mp4"), state: .done(saved("Lezione 12 - Diritto privato.txt"))),
            ],
            engine: .whisper,
            installedModels: [.accurata]
        )
        return model
    }(), makeUpdater()),
    ("impostazioni-whisper", {
        let model = makeModel()
        model.applyPreviewState(
            screen: .settings,
            engine: .whisper,
            modelDownload: .init(model: .accurata, phase: .downloading(0.42))
        )
        return model
    }(), makeUpdater()),
    ("revisione-in-corso", {
        let model = makeModel()
        model.revision.applyPreviewState(
            enabled: true,
            keys: [.openAI: "x", .deepSeek: "x"],
            balances: [.deepSeek: .value(ProviderBalance(balance: Balance(amount: 8.42, units: "usd"), isAvailable: true))]
        )
        model.applyPreviewState(
            jobs: [
                TranscriptionJob(source: source("Lezione 13 - Diritto privato.mp4"), state: .revising(0.6, .deepSeek)),
                TranscriptionJob(
                    source: source("Lezione 12 - Diritto privato.mp4"),
                    state: .done(saved("Lezione 12 - Diritto privato.txt")),
                    note: .info("Rivista con OpenAI")
                ),
            ],
            balance: balance
        )
        return model
    }(), makeUpdater()),
    ("revisione", {
        let model = makeModel()
        model.revision.applyPreviewState(
            enabled: true,
            order: [.openAI, .deepSeek, .anthropic, .gemini],
            keys: [.openAI: "sk-esempio-8c1d", .deepSeek: "sk-esempio-42fa"],
            keyChecks: [.openAI: .valid, .deepSeek: .valid]
        )
        model.applyPreviewState(balance: balance, screen: .revision)
        return model
    }(), makeUpdater()),
    ("revisione-guida", {
        let model = makeModel()
        model.revision.applyPreviewState(
            enabled: true,
            order: [.openAI, .deepSeek, .anthropic, .gemini],
            keys: [.openAI: "sk-esempio-8c1d", .deepSeek: "sk-esempio-42fa"],
            keyChecks: [.openAI: .valid, .deepSeek: .valid]
        )
        model.revision.previewExpandedProvider = .gemini
        model.applyPreviewState(balance: balance, screen: .revision)
        return model
    }(), makeUpdater()),
    ("revisione-ollama", {
        let model = makeModel()
        model.revision.applyPreviewState(
            enabled: true,
            order: [.ollama, .openAI, .deepSeek, .anthropic, .gemini],
            keys: [.openAI: "sk-esempio-8c1d"],
            keyChecks: [.openAI: .valid],
            ollamaEnabled: true,
            ollamaModels: [
                OllamaModel(name: "gemma4:latest", parameterSize: "8.0B"),
                OllamaModel(name: "ministral-3:14b", parameterSize: "13.9B"),
            ],
            models: [.ollama: "gemma4:latest"]
        )
        model.revision.previewExpandedProvider = .ollama
        model.applyPreviewState(balance: balance, screen: .revision)
        return model
    }(), makeUpdater()),
    ("aggiornamento", {
        let model = makeModel()
        model.applyPreviewState(balance: balance)
        return model
    }(), makeUpdater(available: true)),
]

// MARK: Disegno

@MainActor
func render(_ model: AppModel, updater: Updater, appearance name: NSAppearance.Name) throws -> Data {
    let appearance = NSAppearance(named: name)!
    let content = PopoverView(model: model, updater: updater)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(.rect(cornerRadius: 12, style: .continuous))

    let host = NSHostingView(rootView: content)
    host.appearance = appearance
    let size = host.fittingSize

    // La vista deve stare in una finestra perché i controlli AppKit vengano disegnati.
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )
    window.appearance = appearance
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))

    let scale = 2
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width) * scale,
        pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { throw CocoaError(.fileWriteUnknown) }
    bitmap.size = size
    host.cacheDisplay(in: host.bounds, to: bitmap)

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

for scene in scenes {
    for (suffix, appearance) in [("chiaro", NSAppearance.Name.aqua), ("scuro", .darkAqua)] {
        let file = outputDirectory.appending(path: "\(scene.name)-\(suffix).png")
        try render(scene.model, updater: scene.updater, appearance: appearance).write(to: file)
        print(file.path)
    }
}
