import SwiftUI

/// In cima al popover quando su GitHub c'è una versione più recente.
struct UpdateBanner: View {
    let updater: Updater
    /// Mentre si trascrive, installare chiuderebbe l'app a metà lavoro.
    let isBusy: Bool

    var body: some View {
        if let release = updater.available {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Aggiornamento disponibile")
                        caption(for: release)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    action
                }

                if case .downloading(let fraction) = updater.phase {
                    ProgressView(value: fraction)
                        .controlSize(.small)
                        .accessibilityLabel("Download dell'aggiornamento")
                }
                if let issue = updater.installIssue {
                    Text(issue)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .background(
                Color.accentColor.opacity(0.1),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
    }

    @ViewBuilder private func caption(for release: AppRelease) -> some View {
        switch updater.phase {
        case .downloading(let fraction):
            Text("Download \(Int(fraction * 100))%").monospacedDigit()
        case .installing:
            Text("Installazione, poi Sbobina si riapre…")
        case nil:
            if isBusy {
                Text("Versione \(release.version.description), dopo le trascrizioni in corso")
            } else {
                HStack(spacing: 4) {
                    Text("Versione \(release.version.description) ·")
                    Link("Novità", destination: release.pageURL)
                }
            }
        }
    }

    @ViewBuilder private var action: some View {
        switch updater.phase {
        case .downloading:
            Button("Annulla") { updater.cancelInstall() }
                .buttonStyle(.link)
        case .installing:
            ProgressView().controlSize(.small)
        case nil:
            Button(updater.installIssue == nil ? "Installa" : "Riprova") { updater.install() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isBusy)
        }
    }
}
