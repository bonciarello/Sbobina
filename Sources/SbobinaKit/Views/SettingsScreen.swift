import AppKit
import SwiftUI

struct SettingsScreen: View {
    let model: AppModel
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

            apiKeySection

            Divider()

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

    private var launchAtLoginBinding: Binding<Bool> {
        Binding { model.launchAtLogin } set: { model.setLaunchAtLogin($0) }
    }

    private static var versionLabel: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { "Sbobina \($0)" } ?? "Sbobina"
    }
}
