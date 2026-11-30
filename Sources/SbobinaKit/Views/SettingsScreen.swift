import AppKit
import SwiftUI

struct SettingsScreen: View {
    let model: AppModel
    let updater: Updater
    @State private var draftKey = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                model.screen = .main
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Impostazioni").font(.headline)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Indietro")

            HStack {
                Text("Trascrivi con")
                Spacer()
                Picker("Trascrivi con", selection: engineBinding) {
                    ForEach(TranscriptionEngine.allCases) { engine in
                        Text(engine.label).tag(engine)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }

            switch model.engine {
            case .deepgram: apiKeySection
            case .whisper: whisperSection
            }

            Divider()

            revisionRow

            HStack {
                Text("Lingua dell'audio")
                Spacer()
                Picker("Lingua dell'audio", selection: languageBinding) {
                    ForEach(TranscriptionLanguage.allCases) { language in
                        Text(language.label).tag(language)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Apri al login")
                    Spacer()
                    Toggle("Apri al login", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                if let issue = model.loginItemIssue {
                    Text(issue).font(.callout).foregroundStyle(.red)
                }
            }

            updatesSection

            Divider()

            HStack {
                Text(Self.versionLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Esci da Sbobina") { NSApp.terminate(nil) }
                    .controlSize(.small)
            }
        }
    }

    // MARK: Revisione

    /// Porta alla schermata della revisione con l'AI, con un riassunto dello stato.
    private var revisionRow: some View {
        Button {
            model.screen = .revision
        } label: {
            HStack(spacing: 6) {
                Text("Revisione del testo")
                Spacer()
                Text(revisionSummary)
                    .foregroundStyle(model.revision.isMissingProviders ? Color.orange : Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Revisione del testo, \(revisionSummary)")
    }

    private var revisionSummary: String {
        let revision = model.revision
        guard revision.isEnabled else { return "Spenta" }
        let providers = revision.activeProviders
        guard let first = providers.first else { return "Nessun servizio pronto" }
        return providers.count == 1 ? first.label : "\(first.label) + \(providers.count - 1)"
    }

    // MARK: Aggiornamenti

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Aggiornamenti")
                Spacer()
                if updater.isChecking {
                    ProgressView().controlSize(.small)
                }
                Button("Controlla ora") { updater.checkNow() }
                    .controlSize(.small)
                    .disabled(updater.isChecking || updater.phase != nil || updater.currentVersion == nil)
            }
            updateStatus
        }
    }

    @ViewBuilder private var updateStatus: some View {
        if let release = updater.available {
            HStack(spacing: 4) {
                Text("È disponibile la versione \(release.version.description).")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Installa") {
                    model.screen = .main
                    updater.install()
                }
                .buttonStyle(.link)
                .disabled(model.isBusy || updater.phase != nil)
            }
            .font(.callout)
        } else {
            switch updater.lastOutcome {
            case .upToDate(let date):
                note("Sbobina è aggiornata. Ultimo controllo alle \(date.formatted(date: .omitted, time: .shortened)).")
            case .failed(let reason):
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            case nil:
                note("Le nuove versioni compaiono in cima a questo pannello.")
            }
        }
    }

    // MARK: Chiave API

    private var apiKeySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Chiave API Deepgram")
            HStack(spacing: 6) {
                SecureField(
                    "Chiave API Deepgram",
                    text: $draftKey,
                    prompt: Text(model.hasAPIKey ? "Incolla una nuova chiave" : "Incolla la chiave")
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveKey)

                Button("Salva", action: saveKey)
                    .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            keyStatus
        }
    }

    @ViewBuilder private var keyStatus: some View {
        switch model.keyCheck {
        case .checking:
            note("Verifica in corso…")
        case .invalid:
            HStack(spacing: 4) {
                Text("Deepgram non riconosce questa chiave.")
                    .foregroundStyle(.red)
                Spacer()
                removeButton
            }
            .font(.callout)
        case .unverified(let reason):
            note("Chiave salvata, ma non verificata: \(reason)")
        case .idle, .valid:
            if let hint = model.keyHint {
                HStack(spacing: 4) {
                    Text(model.keyCheck == .valid ? "Chiave valida, termina con \(hint)." : "Chiave salvata, termina con \(hint).")
                        .foregroundStyle(.secondary)
                    Spacer()
                    removeButton
                }
                .font(.callout)
            } else {
                HStack(spacing: 4) {
                    Text("Resta nel Portachiavi di questo Mac.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Link("Crea una chiave", destination: URL(string: "https://console.deepgram.com/")!)
                }
                .font(.callout)
            }
        }
    }

    // MARK: Whisper

    private var whisperSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Qualità")
                Spacer()
                Picker("Qualità", selection: whisperModelBinding) {
                    ForEach(WhisperModel.allCases) { option in
                        Text("\(option.label) · \(option.formattedSize)").tag(option)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            note("\(model.whisperModel.summary) Modello \(model.whisperModel.modelName).")
            modelStatus
                .padding(.top, 2)
            if let issue = model.modelIssue {
                Text(issue)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.otherModelsSize > 0, model.modelDownload == nil {
                HStack(spacing: 4) {
                    Text("Altri modelli sul Mac: \(model.otherModelsSize.formatted(.byteCount(style: .file))).")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Elimina") { model.deleteOtherModels() }
                        .buttonStyle(.link)
                }
                .font(.callout)
            }
        }
    }

    @ViewBuilder private var modelStatus: some View {
        let selected = model.whisperModel
        if let download = model.modelDownload {
            if download.model == selected {
                VStack(alignment: .leading, spacing: 3) {
                    switch download.phase {
                    case .downloading(let fraction):
                        ProgressView(value: fraction)
                            .controlSize(.small)
                            .accessibilityLabel("Download del modello")
                        HStack(spacing: 4) {
                            Text("Download \(Int(fraction * 100))% di \(selected.formattedSize)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer()
                            cancelDownloadButton
                        }
                        .font(.callout)
                    case .verifying:
                        ProgressView()
                            .progressViewStyle(.linear)
                            .controlSize(.small)
                            .accessibilityLabel("Verifica del modello")
                        note("Verifica del file scaricato…")
                    }
                }
            } else {
                HStack(spacing: 4) {
                    Text("Sta scaricando la qualità \(download.model.label.lowercased()).")
                        .foregroundStyle(.secondary)
                    Spacer()
                    cancelDownloadButton
                }
                .font(.callout)
            }
        } else if model.installedModels.contains(selected) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Pronto. I file non lasciano questo Mac.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Elimina") { model.deleteWhisperModel() }
                    .buttonStyle(.link)
                    .disabled(model.activity != .idle)
                    .help("Cancella il modello dal disco")
            }
            .font(.callout)
        } else {
            HStack(spacing: 8) {
                Button("Scarica \(selected.formattedSize)") { model.downloadWhisperModel() }
                    .buttonStyle(.borderedProminent)
                Text("Una volta sola, poi funziona anche offline.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cancelDownloadButton: some View {
        Button("Annulla") { model.cancelModelDownload() }
            .buttonStyle(.link)
    }

    private var removeButton: some View {
        Button("Rimuovi") { model.removeAPIKey() }
            .buttonStyle(.link)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func saveKey() {
        model.saveAPIKey(draftKey)
        draftKey = ""
    }

    // MARK: Collegamenti al modello

    private var languageBinding: Binding<TranscriptionLanguage> {
        Binding { model.language } set: { model.setLanguage($0) }
    }

    private var engineBinding: Binding<TranscriptionEngine> {
        Binding { model.engine } set: { model.setEngine($0) }
    }

    private var whisperModelBinding: Binding<WhisperModel> {
        Binding { model.whisperModel } set: { model.setWhisperModel($0) }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding { model.launchAtLogin } set: { model.setLaunchAtLogin($0) }
    }

    private static var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "Sbobina \($0)" } ?? "Sbobina"
    }
}
