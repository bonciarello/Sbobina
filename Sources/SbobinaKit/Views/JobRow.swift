import AppKit
import SwiftUI

/// Una riga per ogni file: nome, stato e le azioni possibili in quel momento.
struct JobRow: View {
    let job: TranscriptionJob
    let model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(job.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                status
            }
            Spacer(minLength: 8)
            actions
        }
    }

    @ViewBuilder private var status: some View {
        switch job.state {
        case .queued:
            caption("In coda")
        case .preparing:
            caption("Preparazione dell'audio…")
        case .uploading(let fraction):
            ProgressView(value: fraction)
                .controlSize(.small)
                .accessibilityLabel("Caricamento")
            caption("Caricamento \(Int(fraction * 100))%")
                .monospacedDigit()
        case .transcribing:
            ProgressView()
                .progressViewStyle(.linear)
                .controlSize(.small)
                .accessibilityLabel("Trascrizione in corso")
            caption("Trascrizione in corso…")
        case .loadingModel:
            ProgressView()
                .progressViewStyle(.linear)
                .controlSize(.small)
                .accessibilityLabel("Caricamento del modello")
            caption("Caricamento del modello…")
        case .recognizing(let fraction):
            ProgressView(value: fraction)
                .controlSize(.small)
                .accessibilityLabel("Trascrizione sul Mac")
            caption("Trascrizione sul Mac \(Int(fraction * 100))%")
                .monospacedDigit()
        case .revising(let fraction, let provider):
            ProgressView(value: fraction)
                .controlSize(.small)
                .accessibilityLabel("Revisione del testo")
            caption("Revisione con \(provider.label) \(Int(fraction * 100))%")
                .monospacedDigit()
        case .done(let file):
            caption("Salvata come \(file.lastPathComponent)")
                .lineLimit(1)
                .truncationMode(.middle)
            switch job.note {
            case .info(let text):
                caption(text)
                    .fixedSize(horizontal: false, vertical: true)
            case .warning(let text):
                Label(text, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            case nil:
                EmptyView()
            }
        case .failed(let message):
            Text(message)
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var actions: some View {
        switch job.state {
        case .done(let file):
            Button("Apri") { NSWorkspace.shared.open(file) }
                .controlSize(.small)
            iconButton("magnifyingglass", "Mostra nel Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
        case .failed:
            iconButton("xmark", "Rimuovi dall'elenco") { model.remove(job.id) }
        case .queued, .preparing, .uploading, .transcribing, .loadingModel, .recognizing, .revising:
            iconButton("xmark", "Annulla") { model.remove(job.id) }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(label)
    }
}
