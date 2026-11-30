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
                note("Se un servizio ha finito il credito o non risponde, il testo passa al successivo. Quelli senza chiave, e Ollama se è spento, vengono saltati.")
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

            if settings.isMissingProviders {
                Label("Aggiungi una chiave o attiva Ollama, altrimenti il testo resta com'è.", systemImage: "exclamationmark.triangle.fill")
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

/// Un servizio: posizione, stato della chiave, frecce per l'ordine. Un clic apre chiave e modello
/// (per Ollama: interruttore, indirizzo e modello installato).
private struct ProviderRow: View {
    let provider: RevisionProvider
    let position: Int
    let count: Int
    let settings: RevisionSettings
    let isExpanded: Bool
    let toggle: () -> Void

    @State private var draftKey = ""
    @State private var draftModel: String
    @State private var draftAddress: String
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
        _draftAddress = State(initialValue: settings.ollamaURL.absoluteString)
        _showsGuide = State(initialValue: isExpanded && !settings.isReady(provider))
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
                            .foregroundStyle(settings.isReady(provider) ? .primary : .secondary)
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
                .accessibilityHint(isExpanded ? "Chiude le impostazioni" : "Apre le impostazioni")

                HStack(spacing: 0) {
                    arrow("chevron.up", "Prova prima", offset: -1, disabled: position == 0)
                    arrow("chevron.down", "Prova dopo", offset: 1, disabled: position == count - 1)
                }
            }
            .padding(.vertical, 8)

            if isExpanded {
                Group {
                    if provider.isLocal { ollamaEditor } else { editor }
                }
                .padding(.bottom, 10)
            }
        }
        .onChange(of: isExpanded) { _, open in
            if open {
                draftModel = settings.model(for: provider)
                draftAddress = settings.ollamaURL.absoluteString
                // Senza chiave la guida è la prima cosa che serve.
                showsGuide = !settings.isReady(provider)
                if provider.isLocal, settings.isOllamaEnabled { settings.refreshOllamaModels() }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if provider.isLocal {
            ollamaStatus
        } else {
            keyStatusBadge
        }
    }

    @ViewBuilder private var ollamaStatus: some View {
        if !settings.isOllamaEnabled {
            Text("Spento")
                .font(.callout)
                .foregroundStyle(.tertiary)
        } else if settings.ollamaStatus == .loading {
            ProgressView().controlSize(.mini)
        } else if case .failed = settings.ollamaStatus {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help("Ollama non risponde")
        } else if settings.model(for: provider).isEmpty {
            Text("Scegli un modello")
                .font(.callout)
                .foregroundStyle(.orange)
        } else {
            Text(settings.model(for: provider))
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder private var keyStatusBadge: some View {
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

            guide(title: "Come creare la chiave")
        }
    }

    // MARK: Ollama

    private var ollamaEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Usa Ollama")
                Spacer()
                Toggle("Usa Ollama", isOn: ollamaEnabledBinding)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .font(.callout)

            HStack(spacing: 6) {
                Text("Indirizzo")
                    .foregroundStyle(.secondary)
                TextField("Indirizzo di Ollama", text: $draftAddress, prompt: Text(RevisionProvider.ollama.productionURL.absoluteString))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .onSubmit(saveAddress)
            }
            .font(.callout)

            HStack(spacing: 6) {
                Text("Modello")
                    .foregroundStyle(.secondary)
                ollamaModelPicker
                Spacer(minLength: 0)
                Button {
                    saveAddress()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(settings.ollamaStatus == .loading)
                .help("Aggiorna l'elenco dei modelli")
                .accessibilityLabel("Aggiorna")
            }
            .font(.callout)

            ollamaStatusLine
            guide(title: "Come installare Ollama")
        }
    }

    @ViewBuilder private var ollamaModelPicker: some View {
        let models = settings.ollamaModels
        let current = settings.model(for: provider)
        if models.isEmpty && current.isEmpty {
            Text("Nessuno").foregroundStyle(.tertiary)
        } else {
            Picker("Modello", selection: ollamaModelBinding) {
                if !current.isEmpty, !models.contains(where: { $0.name == current }) {
                    Text(current).tag(current)
                }
                ForEach(models, id: \.name) { model in
                    Text(model.parameterSize.map { "\(model.name) · \($0)" } ?? model.name).tag(model.name)
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    @ViewBuilder private var ollamaStatusLine: some View {
        Group {
            switch settings.ollamaStatus {
            case .loading:
                Text("Cerco Ollama…").foregroundStyle(.secondary)
            case .failed(let reason):
                HStack(spacing: 4) {
                    Text(reason.prefix(1).uppercased() + reason.dropFirst() + ".").foregroundStyle(.red)
                    Spacer()
                    Link("Scarica Ollama", destination: provider.keysPage)
                }
            case .ready(let models) where models.isEmpty:
                Text("Nessun modello installato: segui la guida qui sotto.").foregroundStyle(.orange)
            case .ready(let models) where !models.contains(where: { $0.name == settings.model(for: provider) }):
                Text("Il modello scelto non è installato in Ollama.").foregroundStyle(.orange)
            case .ready, .idle:
                Text(privacyNote).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var privacyNote: String {
        let host = settings.ollamaURL.host() ?? ""
        return ["localhost", "127.0.0.1", "::1"].contains(host)
            ? "Gira su questo Mac: il testo non va su Internet ed è gratis."
            : "Il testo va solo al computer \(host), non su Internet."
    }

    private var ollamaEnabledBinding: Binding<Bool> {
        Binding { settings.isOllamaEnabled } set: { settings.setOllamaEnabled($0) }
    }

    private var ollamaModelBinding: Binding<String> {
        Binding { settings.model(for: provider) } set: { settings.setModel($0, for: provider) }
    }

    private func saveAddress() {
        if settings.setOllamaAddress(draftAddress) {
            draftAddress = settings.ollamaURL.absoluteString
        }
    }

    private func guide(title: String) -> some View {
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
            Text(title)
                .font(.callout)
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
