import SwiftUI

/// Revisione del testo con l'AI: interruttore, stile e servizi in ordine di utilizzo.
struct RevisionScreen: View {
    let model: AppModel
    let settings: RevisionSettings

    @State private var expanded: RevisionProvider?

    init(model: AppModel, settings: RevisionSettings) {
        self.model = model
        self.settings = settings
        _expanded = State(initialValue: settings.previewExpandedProvider)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                model.screen = .settings
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Revisione del testo").font(.headline)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Indietro")

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Migliora il testo con l'AI")
                    Spacer()
                    Toggle("Migliora il testo con l'AI", isOn: enabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                note("Dopo la trascrizione un servizio di AI rilegge il testo. Si salva solo la versione rivista.")
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Intervento")
                    Spacer()
                    Picker("Intervento", selection: styleBinding) {
                        ForEach(RevisionStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                note(settings.style.summary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Servizi, in ordine di utilizzo")
                note("Se un servizio ha finito il credito o non risponde, il testo passa al successivo. Quelli senza chiave vengono saltati.")
            }

            VStack(spacing: 0) {
                ForEach(Array(settings.order.enumerated()), id: \.element) { index, provider in
                    if index > 0 { Divider() }
                    ProviderRow(
                        provider: provider,
                        position: index,
                        count: settings.order.count,
                        settings: settings,
                        isExpanded: expanded == provider
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            expanded = expanded == provider ? nil : provider
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .background(
                Color.primary.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )

            if settings.isMissingKeys {
                Label("Aggiungi almeno una chiave, altrimenti il testo resta com'è.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var enabledBinding: Binding<Bool> {
        Binding { settings.isEnabled } set: { settings.setEnabled($0) }
    }

    private var styleBinding: Binding<RevisionStyle> {
        Binding { settings.style } set: { settings.setStyle($0) }
    }
}

/// Un servizio: posizione, stato della chiave, frecce per l'ordine. Un clic apre chiave e modello.
private struct ProviderRow: View {
    let provider: RevisionProvider
    let position: Int
    let count: Int
    let settings: RevisionSettings
    let isExpanded: Bool
    let toggle: () -> Void

    @State private var draftKey = ""
    @State private var draftModel: String
    @State private var showsGuide: Bool

    init(
        provider: RevisionProvider,
        position: Int,
        count: Int,
        settings: RevisionSettings,
        isExpanded: Bool,
        toggle: @escaping () -> Void
    ) {
        self.provider = provider
        self.position = position
        self.count = count
        self.settings = settings
        self.isExpanded = isExpanded
        self.toggle = toggle
        _draftModel = State(initialValue: settings.model(for: provider))
        _showsGuide = State(initialValue: isExpanded && !settings.hasKey(provider))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: toggle) {
                    HStack(spacing: 8) {
                        Text("\(position + 1)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 12)
                        Text(provider.label)
                            .foregroundStyle(settings.hasKey(provider) ? .primary : .secondary)
                        Spacer(minLength: 4)
                        status
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(provider.label), posizione \(position + 1)")
                .accessibilityHint(isExpanded ? "Chiude chiave e modello" : "Apre chiave e modello")

                HStack(spacing: 0) {
                    arrow("chevron.up", "Prova prima", offset: -1, disabled: position == 0)
                    arrow("chevron.down", "Prova dopo", offset: 1, disabled: position == count - 1)
                }
            }
            .padding(.vertical, 8)

            if isExpanded {
                editor
                    .padding(.bottom, 10)
            }
        }
        .onChange(of: isExpanded) { _, open in
            if open {
                draftModel = settings.model(for: provider)
                // Senza chiave la guida è la prima cosa che serve.
                showsGuide = !settings.hasKey(provider)
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch settings.keyChecks[provider] {
        case .checking:
            ProgressView().controlSize(.mini)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help("La chiave non funziona")
        case .valid, .idle, nil:
            if let hint = settings.keyHint(provider) {
                Text("…\(hint)")
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
            } else {
                Text("Nessuna chiave")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func arrow(_ symbol: String, _ label: String, offset: Int, disabled: Bool) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { settings.move(provider, by: offset) }
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .frame(width: 18, height: 18)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(label)
        .accessibilityLabel("\(provider.label): \(label.lowercased())")
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SecureField(
                    "Chiave API \(provider.label)",
                    text: $draftKey,
                    prompt: Text(settings.hasKey(provider) ? "Nuova chiave API" : "Chiave API")
                )
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveKey)
                Button("Salva", action: saveKey)
                    .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            keyStatus

            if settings.hasKey(provider) {
                HStack(spacing: 4) {
                    Text("Saldo")
                        .foregroundStyle(.secondary)
                    Spacer()
                    RevisionBalanceValue(provider: provider, settings: settings)
                }
                .font(.callout)
            }

            HStack(spacing: 6) {
                Text("Modello")
                    .foregroundStyle(.secondary)
                TextField("Modello", text: $draftModel, prompt: Text(provider.defaultModel))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .onSubmit { settings.setModel(draftModel, for: provider) }
                    .onChange(of: draftModel) { _, value in settings.setModel(value, for: provider) }
            }
            .font(.callout)

            DisclosureGroup(isExpanded: $showsGuide) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(provider.guide.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(index + 1).")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(LocalizedStringKey(step))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.callout)
                .padding(.top, 4)
            } label: {
                Text("Come creare la chiave")
                    .font(.callout)
            }
        }
    }

    @ViewBuilder private var keyStatus: some View {
        HStack(spacing: 4) {
            switch settings.keyChecks[provider] {
            case .checking:
                Text("Verifica in corso…").foregroundStyle(.secondary)
            case .valid:
                Text("Chiave valida.").foregroundStyle(.secondary)
            case .failed(let reason):
                Text("La chiave non funziona: \(reason).").foregroundStyle(.red)
            case .idle, nil:
                Text(settings.hasKey(provider) ? "Chiave nel Portachiavi." : "Resta nel Portachiavi di questo Mac.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if settings.hasKey(provider) {
                Button("Rimuovi") { settings.removeKey(for: provider) }
                    .buttonStyle(.link)
            } else {
                Link("Crea una chiave", destination: provider.keysPage)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func saveKey() {
        settings.saveKey(draftKey, for: provider)
        draftKey = ""
    }
}
