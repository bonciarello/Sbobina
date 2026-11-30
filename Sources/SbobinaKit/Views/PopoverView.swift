import SwiftUI

/// Contenuto del popover: schermata principale oppure impostazioni.
public struct PopoverView: View {
    private let model: AppModel
    private let updater: Updater

    public init(model: AppModel, updater: Updater) {
        self.model = model
        self.updater = updater
    }

    public var body: some View {
        Group {
            switch model.screen {
            case .main: MainScreen(model: model, updater: updater)
            case .settings: SettingsScreen(model: model, updater: updater)
            }
        }
        .padding(14)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct MainScreen: View {
    let model: AppModel
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if updater.available != nil {
                UpdateBanner(updater: updater, isBusy: model.isBusy)
            }
            DropZone(model: model)
            switch model.engine {
            case .deepgram: BalanceRow(model: model)
            case .whisper: LocalEngineRow(model: model)
            }

            if !model.jobs.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.jobs) { job in
                        JobRow(job: job, model: model)
                    }
                }
            }

            Divider()
            HStack {
                Button("Apri cartella Trascrizioni") { model.openTranscriptsFolder() }
                    .buttonStyle(.borderless)
                Spacer()
                Button {
                    model.screen = .settings
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Impostazioni")
                .accessibilityLabel("Impostazioni")
            }
        }
    }
}

/// Area dove trascinare i file. Un clic apre il pannello di scelta.
struct DropZone: View {
    let model: AppModel
    @State private var isTargeted = false

    private let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        Group {
            if model.isReady {
                Button {
                    model.chooseFiles()
                } label: {
                    label
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scegli un audio o un video da trascrivere")
            } else {
                setupNeeded
            }
        }
        .background(shape.fill(isTargeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
        .overlay(
            shape.strokeBorder(
                isTargeted ? Color.accentColor : Color.primary.opacity(0.22),
                style: StrokeStyle(lineWidth: 1, dash: isTargeted ? [] : [5, 4])
            )
        )
        .dropDestination(for: URL.self) { urls, _ in
            model.enqueue(urls)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }

    private var label: some View {
        VStack(spacing: 5) {
            Image(systemName: "waveform")
                .font(.system(size: 22))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)
                .padding(.bottom, 3)
            Text(isTargeted ? "Rilascia per trascrivere" : "Trascina qui un audio o un video")
            Text("oppure fai clic per scegliere un file")
                .font(.callout)
                .foregroundStyle(.secondary)
                .opacity(isTargeted ? 0 : 1)
        }
        .frame(maxWidth: .infinity, minHeight: 124)
        .contentShape(shape)
    }

    private var setupNeeded: some View {
        VStack(spacing: 8) {
            if model.engine == .whisper, let download = model.modelDownload {
                Text("Download del modello Whisper…")
                switch download.phase {
                case .downloading(let fraction):
                    ProgressView(value: fraction)
                        .controlSize(.small)
                        .frame(maxWidth: 180)
                    Text("\(Int(fraction * 100))% di \(download.model.formattedSize)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                case .verifying:
                    ProgressView().controlSize(.small)
                    Text("Verifica del file…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(model.engine == .deepgram ? "Serve la chiave API di Deepgram" : "Serve un modello Whisper da scaricare")
                    .multilineTextAlignment(.center)
                Button("Apri Impostazioni") { model.screen = .settings }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 124)
    }
}

/// Al posto del saldo, quando si trascrive sul Mac.
struct LocalEngineRow: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Text("Whisper sul Mac")
                .foregroundStyle(.secondary)
            Spacer()
            Text("Qualità \(model.whisperModel.label.lowercased())")
            Image(systemName: "lock.fill")
                .foregroundStyle(.secondary)
                .help("I file non lasciano questo Mac")
                .accessibilityLabel("I file non lasciano questo Mac")
        }
    }
}

struct BalanceRow: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Text("Saldo Deepgram")
                .foregroundStyle(.secondary)
            Spacer()
            value
            Button {
                model.refreshBalance(force: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(!model.hasAPIKey || model.isLoadingBalance)
            .help("Aggiorna il saldo")
            .accessibilityLabel("Aggiorna il saldo")
        }
    }

    @ViewBuilder private var value: some View {
        if let issue = model.balanceIssue {
            Text(issue).foregroundStyle(.secondary)
        } else if let balance = model.balance {
            Text(balance.formatted)
                .monospacedDigit()
                .opacity(model.isLoadingBalance ? 0.5 : 1)
        } else if model.isLoadingBalance {
            ProgressView().controlSize(.small)
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }
}
