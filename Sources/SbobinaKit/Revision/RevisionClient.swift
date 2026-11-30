import Foundation

public enum RevisionError: Error, Equatable, LocalizedError {
    case invalidKey
    case noCredit
    case rateLimited
    case modelNotFound
    case refused
    case truncated
    case suspiciousOutput
    case server(status: Int, message: String?)
    case unexpectedResponse
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKey: "chiave non valida"
        case .noCredit: "credito esaurito"
        case .rateLimited: "troppe richieste"
        case .modelNotFound: "modello non disponibile"
        case .refused: "il servizio ha rifiutato il testo"
        case .truncated: "risposta incompleta"
        case .suspiciousOutput: "risposta troppo corta rispetto al testo"
        case .server(let status, let message):
            message.map { "errore \(status): \($0)" } ?? "errore \(status)"
        case .unexpectedResponse: "risposta non riconosciuta"
        case .network(let reason): reason
        }
    }
}

/// Credito di un servizio di AI.
public struct ProviderBalance: Equatable, Sendable {
    public let balance: Balance
    /// Falso quando il credito non basta più per nuove richieste.
    public let isAvailable: Bool

    public init(balance: Balance, isAvailable: Bool) {
        self.balance = balance
        self.isAvailable = isAvailable
    }
}

/// Modello installato in Ollama.
public struct OllamaModel: Equatable, Hashable, Sendable {
    public let name: String
    /// Per esempio "8.0B". Manca nei server che non lo dicono.
    public let parameterSize: String?

    public init(name: String, parameterSize: String? = nil) {
        self.name = name
        self.parameterSize = parameterSize
    }
}

/// Chiamate HTTP ai servizi: rilettura di un pezzo di testo e controllo della chiave.
public struct RevisionClient: Sendable {
    public let provider: RevisionProvider
    private let apiKey: String
    private let model: String
    private let baseURL: URL
    private let session: URLSession

    /// Abbastanza per qualche migliaio di parole rilette, ragionamento del modello compreso.
    static let maxOutputTokens = 16_000
    /// Memoria di contesto chiesta a Ollama: istruzioni, un pezzo da 6.000 caratteri e la sua
    /// versione rivista ci stanno con margine. Il valore predefinito di Ollama può essere più basso
    /// e taglierebbe il testo senza avvisare.
    static let ollamaContextTokens = 8_192
    static let ollamaOutputTokens = 6_000

    public init(
        provider: RevisionProvider,
        apiKey: String,
        model: String,
        baseURL: URL? = nil,
        session: URLSession = .shared
    ) {
        self.provider = provider
        self.apiKey = apiKey
        self.model = model
        self.baseURL = baseURL ?? provider.productionURL
        self.session = session
    }

    // MARK: Rilettura

    /// Rilegge un pezzo di trascrizione con lo stile scelto.
    public func revise(_ text: String, style: RevisionStyle) async throws -> String {
        let request = try reviseRequest(text, style: style)
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
        return try Self.revisedText(from: data, provider: provider)
    }

    func reviseRequest(_ text: String, style: RevisionStyle) throws -> URLRequest {
        let userMessage = "<transcript>\n\(text)\n</transcript>"
        let body: [String: Any]
        var request: URLRequest

        switch provider {
        case .openAI:
            request = URLRequest(url: baseURL.appending(path: "v1/responses"))
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            body = [
                "model": model,
                "instructions": style.instructions,
                "input": userMessage,
                "max_output_tokens": Self.maxOutputTokens,
                "store": false,
            ]

        case .anthropic:
            request = URLRequest(url: baseURL.appending(path: "v1/messages"))
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            var anthropicBody: [String: Any] = [
                "model": model,
                "max_tokens": Self.maxOutputTokens,
                "system": style.instructions,
                "messages": [["role": "user", "content": userMessage]],
            ]
            // Rilettura semplice: poco ragionamento basta. Solo i modelli che lo accettano.
            if Self.anthropicSupportsEffort(model) {
                anthropicBody["output_config"] = ["effort": "low"]
            }
            // Se un filtro di sicurezza rifiuta il testo, Anthropic riprova da sé con un altro modello.
            if Self.anthropicSupportsFallbacks(model) {
                anthropicBody["fallbacks"] = "default"
                request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            }
            body = anthropicBody

        case .gemini:
            request = URLRequest(url: baseURL.appending(path: "v1beta/models/\(model):generateContent"))
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            body = [
                "systemInstruction": ["parts": [["text": style.instructions]]],
                "contents": [["role": "user", "parts": [["text": userMessage]]]],
                "generationConfig": ["maxOutputTokens": Self.maxOutputTokens],
            ]

        case .deepSeek:
            request = URLRequest(url: baseURL.appending(path: "chat/completions"))
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            body = [
                "model": model,
                "messages": [
                    ["role": "system", "content": style.instructions],
                    ["role": "user", "content": userMessage],
                ],
                "max_tokens": Self.maxOutputTokens,
                "stream": false,
            ]

        case .ollama:
            request = URLRequest(url: baseURL.appending(path: "api/chat"))
            body = [
                "model": model,
                "messages": [
                    ["role": "system", "content": style.instructions],
                    ["role": "user", "content": userMessage],
                ],
                "stream": false,
                // Il ragionamento allunga molto i tempi su un Mac e qui non serve.
                "think": false,
                "options": [
                    "num_ctx": Self.ollamaContextTokens,
                    "num_predict": Self.ollamaOutputTokens,
                    "temperature": 0.3,
                ],
            ]
        }

        request.httpMethod = "POST"
        // Un modello locale deve prima caricarsi in memoria e poi scrive più piano dei servizi online.
        request.timeoutInterval = provider.isLocal ? 15 * 60 : 5 * 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func anthropicSupportsEffort(_ model: String) -> Bool {
        ["claude-fable-5", "claude-mythos-5", "claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-opus-4-8", "claude-opus-4-7"]
            .contains { model.hasPrefix($0) }
    }

    static func anthropicSupportsFallbacks(_ model: String) -> Bool {
        ["claude-fable-5-2", "claude-fable-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"].contains(model)
    }

    // MARK: Risposte

    static func revisedText(from data: Data, provider: RevisionProvider) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RevisionError.unexpectedResponse
        }

        let text: String
        switch provider {
        case .openAI:
            if json["status"] as? String == "incomplete" { throw RevisionError.truncated }
            let output = json["output"] as? [[String: Any]] ?? []
            let parts = output
                .filter { $0["type"] as? String == "message" }
                .flatMap { $0["content"] as? [[String: Any]] ?? [] }
            if parts.contains(where: { $0["type"] as? String == "refusal" }) { throw RevisionError.refused }
            text = parts
                .filter { $0["type"] as? String == "output_text" }
                .compactMap { $0["text"] as? String }
                .joined()

        case .anthropic:
            switch json["stop_reason"] as? String {
            case "refusal": throw RevisionError.refused
            case "max_tokens": throw RevisionError.truncated
            default: break
            }
            let content = json["content"] as? [[String: Any]] ?? []
            text = content
                .filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined()

        case .gemini:
            guard let candidate = (json["candidates"] as? [[String: Any]])?.first else {
                // Senza candidati il testo è stato bloccato già in ingresso.
                if json["promptFeedback"] != nil { throw RevisionError.refused }
                throw RevisionError.unexpectedResponse
            }
            switch candidate["finishReason"] as? String {
            case "MAX_TOKENS": throw RevisionError.truncated
            case "SAFETY", "RECITATION", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII": throw RevisionError.refused
            default: break
            }
            let parts = (candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            text = parts
                .filter { $0["thought"] as? Bool != true }
                .compactMap { $0["text"] as? String }
                .joined()

        case .deepSeek:
            guard let choice = (json["choices"] as? [[String: Any]])?.first else {
                throw RevisionError.unexpectedResponse
            }
            switch choice["finish_reason"] as? String {
            case "length": throw RevisionError.truncated
            case "content_filter": throw RevisionError.refused
            default: break
            }
            text = (choice["message"] as? [String: Any])?["content"] as? String ?? ""

        case .ollama:
            if json["done_reason"] as? String == "length" { throw RevisionError.truncated }
            let content = (json["message"] as? [String: Any])?["content"] as? String ?? ""
            text = Self.removingThinking(content)
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RevisionError.unexpectedResponse }
        return trimmed
    }

    /// Alcuni modelli locali scrivono il ragionamento nel testo, tra `<think>` e `</think>`.
    static func removingThinking(_ text: String) -> String {
        text.replacing(/<think>[\s\S]*?<\/think>/, with: "")
    }

    /// Traduce le risposte d'errore dei servizi in pochi casi comuni.
    static func error(status: Int, body: Data) -> RevisionError {
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        let detail = json?["error"] as? [String: Any]
        // Ollama manda l'errore come semplice testo: {"error": "model 'x' not found"}.
        let message = (detail?["message"] as? String) ?? (json?["message"] as? String) ?? (json?["error"] as? String)
        let code = [detail?["code"] as? String, detail?["type"] as? String, detail?["status"] as? String]
            .compactMap { $0?.lowercased() }
        let lowered = message?.lowercased() ?? ""

        let creditWords = ["insufficient_quota", "insufficient balance", "credit balance", "billing", "quota", "exceeded your current quota"]
        let mentionsCredit = code.contains { $0.contains("insufficient_quota") || $0.contains("billing") }
            || creditWords.contains { lowered.contains($0) }

        switch status {
        case 401:
            return .invalidKey
        case 402:
            return .noCredit
        case 400 where lowered.contains("api key not valid") || code.contains("api_key_invalid"):
            // Gemini risponde 400 a una chiave sbagliata.
            return .invalidKey
        case 400 where lowered.contains("credit balance"):
            // Anthropic segnala così il credito finito.
            return .noCredit
        case 403 where lowered.contains("api key") || lowered.contains("permission"):
            return .invalidKey
        case 404:
            return .modelNotFound
        case 429:
            return mentionsCredit ? .noCredit : .rateLimited
        default:
            return .server(status: status, message: message.map { String($0.prefix(120)) })
        }
    }

    // MARK: Controllo della chiave

    /// Controlla la chiave chiedendo l'elenco dei modelli: è gratuito con tutti i servizi.
    /// Con Ollama controlla solo che risponda.
    public func verifyKey() async throws {
        var request: URLRequest
        switch provider {
        case .openAI:
            request = URLRequest(url: baseURL.appending(path: "v1/models"))
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            request = URLRequest(url: baseURL.appending(path: "v1/models"))
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        case .gemini:
            request = URLRequest(url: baseURL.appending(path: "v1beta/models"))
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        case .deepSeek:
            request = URLRequest(url: baseURL.appending(path: "models"))
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .ollama:
            _ = try await ollamaModels()
            return
        }
        request.timeoutInterval = 30

        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
    }

    // MARK: Modelli di Ollama

    /// Modelli scaricati in Ollama (`GET /api/tags`), in ordine alfabetico.
    public func ollamaModels() async throws -> [OllamaModel] {
        var request = URLRequest(url: baseURL.appending(path: "api/tags"))
        request.timeoutInterval = 10
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
        return try Self.ollamaModels(from: data)
    }

    static func ollamaModels(from data: Data) throws -> [OllamaModel] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]]
        else { throw RevisionError.unexpectedResponse }
        return models
            .compactMap { model -> OllamaModel? in
                guard let name = (model["name"] ?? model["model"]) as? String, !name.isEmpty else { return nil }
                // Modelli che servono solo a calcolare vettori: non sanno scrivere.
                let capabilities = model["capabilities"] as? [String]
                if let capabilities, !capabilities.contains("completion") { return nil }
                let size = (model["details"] as? [String: Any])?["parameter_size"] as? String
                return OllamaModel(name: name, parameterSize: size.flatMap { $0.isEmpty ? nil : $0 })
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Saldo

    /// Credito rimasto. Solo DeepSeek lo espone con la chiave API (`GET /user/balance`).
    public func balance() async throws -> ProviderBalance {
        guard provider.reportsBalance else { throw RevisionError.unexpectedResponse }
        var request = URLRequest(url: baseURL.appending(path: "user/balance"))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30

        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.error(status: status, body: data) }
        return try Self.balance(from: data)
    }

    static func balance(from data: Data) throws -> ProviderBalance {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let infos = json["balance_infos"] as? [[String: Any]]
        else { throw RevisionError.unexpectedResponse }

        let isAvailable = json["is_available"] as? Bool ?? true
        // Un conto può avere saldi in più valute: si preferisce il dollaro.
        let info = infos.first { ($0["currency"] as? String)?.uppercased() == "USD" } ?? infos.first
        guard let info,
              let currency = info["currency"] as? String,
              let amount = (info["total_balance"] as? String).flatMap(Double.init) ?? (info["total_balance"] as? Double)
        else {
            // Nessun saldo registrato: un conto mai ricaricato.
            return ProviderBalance(balance: Balance(amount: 0, units: "usd"), isAvailable: isAvailable)
        }
        return ProviderBalance(balance: Balance(amount: amount, units: currency.lowercased()), isAvailable: isAvailable)
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .timedOut { throw RevisionError.network("tempo scaduto") }
            if provider.isLocal, [.cannotConnectToHost, .cannotFindHost].contains(error.code) {
                throw RevisionError.network("Ollama non risponde, è aperto?")
            }
            throw RevisionError.network("rete non disponibile")
        }
    }
}
