import Foundation
import Synchronization
import Testing
@testable import SbobinaKit

@Suite("Richieste ai servizi di AI")
struct RevisionClientTests {
    func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("OpenAI: Responses API con chiave Bearer")
    func openAIRequest() throws {
        let client = RevisionClient(provider: .openAI, apiKey: "sk-1", model: "gpt-x")
        let request = try client.reviseRequest("ciao", style: .light)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-1")
        let json = try body(request)
        #expect(json["model"] as? String == "gpt-x")
        #expect((json["instructions"] as? String)?.contains("Edit lightly") == true)
        #expect(json["input"] as? String == "<transcript>\nciao\n</transcript>")
        #expect(json["store"] as? Bool == false)
    }

    @Test("Anthropic: Messages API, versione 2026-10-21, effort basso e fallback sui modelli che li accettano")
    func anthropicRequest() throws {
        let client = RevisionClient(provider: .anthropic, apiKey: "sk-ant", model: "claude-opus-5-5")
        let request = try client.reviseRequest("ciao", style: .fluent)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "sk-ant")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        let json = try body(request)
        #expect(json["model"] as? String == "claude-opus-5-5")
        #expect((json["system"] as? String)?.contains("written prose") == true)
        #expect((json["output_config"] as? [String: String])?["effort"] == "low")
        #expect(json["fallbacks"] as? String == "default")
        #expect(json["temperature"] == nil)

        // Un modello più vecchio non riceve parametri che rifiuterebbe.
        let old = try RevisionClient(provider: .anthropic, apiKey: "k", model: "claude-haiku-4-5")
            .reviseRequest("ciao", style: .light)
        #expect(try body(old)["output_config"] == nil)
        #expect(try body(old)["fallbacks"] == nil)
        #expect(old.value(forHTTPHeaderField: "anthropic-beta") == nil)
    }

    @Test("Gemini: generateContent con il modello nel percorso")
    func geminiRequest() throws {
        let client = RevisionClient(provider: .gemini, apiKey: "AIza", model: "gemini-3.8-flash")
        let request = try client.reviseRequest("ciao", style: .light)
        #expect(
            request.url?.absoluteString
                == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent"
        )
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "AIza")
        let json = try body(request)
        #expect(json["systemInstruction"] != nil)
        #expect((json["contents"] as? [[String: Any]])?.count == 1)
    }

    @Test("DeepSeek: chat completions con messaggio di sistema")
    func deepSeekRequest() throws {
        let client = RevisionClient(provider: .deepSeek, apiKey: "sk-ds", model: "deepseek-flash")
        let request = try client.reviseRequest("ciao", style: .light)
        #expect(request.url?.absoluteString == "https://api.deepseek.com/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ds")
        let messages = try #require(try body(request)["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
    }

    @Test("Legge il testo dalle risposte dei quattro servizi")
    func parsesResponses() throws {
        let openAI = #"{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"Testo rivisto."}]}]}"#
        let anthropic = #"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},{"type":"text","text":"Testo rivisto."}]}"#
        let gemini = #"{"candidates":[{"finishReason":"STOP","content":{"parts":[{"text":"pensiero","thought":true},{"text":"Testo rivisto."}]}}]}"#
        let deepSeek = #"{"choices":[{"finish_reason":"stop","message":{"content":"Testo rivisto."}}]}"#
        for (provider, json) in [(RevisionProvider.openAI, openAI), (.anthropic, anthropic), (.gemini, gemini), (.deepSeek, deepSeek)] {
            #expect(try RevisionClient.revisedText(from: Data(json.utf8), provider: provider) == "Testo rivisto.")
        }
    }

    @Test("Risposte tagliate, rifiutate o vuote sono errori")
    func badResponses() {
        let cases: [(RevisionProvider, String, RevisionError)] = [
            (.openAI, #"{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}"#, .truncated),
            (.openAI, #"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"no"}]}]}"#, .refused),
            (.anthropic, #"{"stop_reason":"refusal","content":[]}"#, .refused),
            (.anthropic, #"{"stop_reason":"max_tokens","content":[{"type":"text","text":"a metà"}]}"#, .truncated),
            (.gemini, #"{"candidates":[{"finishReason":"SAFETY","content":{"parts":[]}}]}"#, .refused),
            (.gemini, #"{"promptFeedback":{"blockReason":"SAFETY"}}"#, .refused),
            (.deepSeek, #"{"choices":[{"finish_reason":"length","message":{"content":"a metà"}}]}"#, .truncated),
            (.deepSeek, #"{"choices":[{"finish_reason":"stop","message":{"content":"  "}}]}"#, .unexpectedResponse),
        ]
        for (provider, json, expected) in cases {
            #expect(throws: expected) { try RevisionClient.revisedText(from: Data(json.utf8), provider: provider) }
        }
    }

    @Test("Riconosce credito finito, chiave sbagliata e limiti dei quattro servizi")
    func errors() {
        func error(_ status: Int, _ json: String) -> RevisionError {
            RevisionClient.error(status: status, body: Data(json.utf8))
        }
        // OpenAI
        #expect(error(429, #"{"error":{"message":"You exceeded your current quota","type":"insufficient_quota","code":"insufficient_quota"}}"#) == .noCredit)
        #expect(error(429, #"{"error":{"message":"Rate limit reached","type":"requests","code":"rate_limit_exceeded"}}"#) == .rateLimited)
        #expect(error(401, #"{"error":{"message":"Incorrect API key"}}"#) == .invalidKey)
        // Anthropic
        #expect(error(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"Your credit balance is too low to access the Anthropic API."}}"#) == .noCredit)
        #expect(error(402, #"{"type":"error","error":{"type":"billing_error","message":"Billing issue"}}"#) == .noCredit)
        // Gemini
        #expect(error(400, #"{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}"#) == .invalidKey)
        #expect(error(429, #"{"error":{"code":429,"message":"You exceeded your current quota, please check your plan and billing details.","status":"RESOURCE_EXHAUSTED"}}"#) == .noCredit)
        // DeepSeek
        #expect(error(402, #"{"error":{"message":"Insufficient Balance","type":"unknown_error"}}"#) == .noCredit)
        // Altro
        #expect(error(404, #"{"error":{"message":"model not found"}}"#) == .modelNotFound)
        #expect(error(503, #"{"error":{"message":"overloaded"}}"#) == .server(status: 503, message: "overloaded"))
    }

    @Test("Ollama: /api/chat senza chiave, senza ragionamento e con contesto ampio")
    func ollamaRequest() throws {
        let client = RevisionClient(
            provider: .ollama, apiKey: "", model: "gemma4", baseURL: URL(string: "http://192.168.1.20:11434")!
        )
        let request = try client.reviseRequest("ciao", style: .light)
        #expect(request.url?.absoluteString == "http://192.168.1.20:11434/api/chat")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.timeoutInterval == 15 * 60)
        let json = try body(request)
        #expect(json["model"] as? String == "gemma4")
        #expect(json["stream"] as? Bool == false)
        #expect(json["think"] as? Bool == false)
        let options = try #require(json["options"] as? [String: Any])
        #expect(options["num_ctx"] as? Int == 8_192)
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
    }

    @Test("Ollama: testo, ragionamento tolto, risposta tagliata, errori in chiaro")
    func ollamaResponses() throws {
        let ok = #"{"message":{"role":"assistant","content":"<think>\nci penso\n</think>\n\nTesto rivisto."},"done":true,"done_reason":"stop"}"#
        #expect(try RevisionClient.revisedText(from: Data(ok.utf8), provider: .ollama) == "Testo rivisto.")
        let cut = #"{"message":{"role":"assistant","content":"a metà"},"done":true,"done_reason":"length"}"#
        #expect(throws: RevisionError.truncated) { try RevisionClient.revisedText(from: Data(cut.utf8), provider: .ollama) }

        #expect(RevisionClient.error(status: 404, body: Data(#"{"error":"model 'nope' not found"}"#.utf8)) == .modelNotFound)
        #expect(
            RevisionClient.error(status: 500, body: Data(#"{"error":"model requires more system memory"}"#.utf8))
                == .server(status: 500, message: "model requires more system memory")
        )
    }

    @Test("Ollama: elenco dei modelli in ordine, senza quelli che non scrivono")
    func ollamaModels() async throws {
        let server = StubProtocol.server { request in
            #expect(request.url?.path() == "/api/tags")
            return (200, #"""
            {"models":[
              {"name":"ministral-3:14b","details":{"parameter_size":"13.9B"},"capabilities":["completion","tools"]},
              {"name":"nomic-embed-text:latest","details":{"parameter_size":"137M"},"capabilities":["embedding"]},
              {"name":"gemma4:latest","details":{"parameter_size":"8.0B"}}
            ]}
            """#)
        }
        let client = RevisionClient(provider: .ollama, apiKey: "", model: "", baseURL: server.baseURL, session: server.session)
        #expect(try await client.ollamaModels() == [
            OllamaModel(name: "gemma4:latest", parameterSize: "8.0B"),
            OllamaModel(name: "ministral-3:14b", parameterSize: "13.9B"),
        ])
    }

    @Test("Ollama spento: un messaggio che dice cosa fare")
    func ollamaUnreachable() async {
        // Porta 9 (discard): nessuno risponde.
        let client = RevisionClient(provider: .ollama, apiKey: "", model: "m", baseURL: URL(string: "http://127.0.0.1:9")!)
        await #expect(throws: RevisionError.network("Ollama non risponde, è aperto?")) {
            try await client.ollamaModels()
        }
    }

    @Test("Una chiamata vera passa dalla rete e restituisce il testo")
    func roundTrip() async throws {
        let server = StubProtocol.server { request in
            #expect(request.url?.path() == "/chat/completions")
            return (200, #"{"choices":[{"finish_reason":"stop","message":{"content":"Ciao a tutti."}}]}"#)
        }
        let client = RevisionClient(
            provider: .deepSeek, apiKey: "k", model: "deepseek-flash",
            baseURL: server.baseURL, session: server.session
        )
        #expect(try await client.revise("ciao a tutti", style: .light) == "Ciao a tutti.")
    }

    @Test("Il controllo della chiave usa l'elenco dei modelli")
    func verifyKey() async throws {
        let paths = Mutex<[String]>([])
        let server = StubProtocol.server { request in
            paths.withLock { $0.append(request.url?.path() ?? "") }
            return request.value(forHTTPHeaderField: "x-goog-api-key") == "buona"
                ? (200, #"{"models":[]}"#)
                : (400, #"{"error":{"code":400,"message":"API key not valid.","status":"INVALID_ARGUMENT"}}"#)
        }
        try await RevisionClient(provider: .gemini, apiKey: "buona", model: "m", baseURL: server.baseURL, session: server.session)
            .verifyKey()
        await #expect(throws: RevisionError.invalidKey) {
            try await RevisionClient(provider: .gemini, apiKey: "no", model: "m", baseURL: server.baseURL, session: server.session)
                .verifyKey()
        }
        #expect(paths.withLock { $0 } == ["/v1beta/models", "/v1beta/models"])
    }
}

@Suite("Revisione a pezzi con passaggio al servizio successivo")
struct TextReviserTests {
    /// Servizio finto: risponde con il testo in maiuscolo, oppure fallisce come indicato.
    final class FakeService: Sendable {
        let provider: RevisionProvider
        let failures: Mutex<[RevisionError?]>
        let calls = Mutex(0)

        /// `failures[i]` decide la chiamata i-esima; oltre la fine dell'elenco risponde sempre.
        init(_ provider: RevisionProvider, failures: [RevisionError?] = []) {
            self.provider = provider
            self.failures = Mutex(failures)
        }

        var step: RevisionStep {
            RevisionStep(provider: provider) { text, _ in
                let failure = self.failures.withLock { $0.isEmpty ? nil : $0.removeFirst() }
                self.calls.withLock { $0 += 1 }
                if let failure { throw failure }
                return text.uppercased()
            }
        }
    }

    static let longText = (1...30).map { "Paragrafo numero \($0). " + String(repeating: "parola ", count: 60) }
        .joined(separator: "\n\n")

    @Test("Divide il testo senza perdere niente e senza superare la lunghezza")
    func chunking() {
        let chunks = TextReviser.chunks(of: Self.longText, maxLength: 1000)
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count <= 1000 })
        let words = { (text: String) in text.split(whereSeparator: \.isWhitespace) }
        #expect(words(chunks.joined(separator: "\n\n")) == words(Self.longText))

        // Un paragrafo unico e lunghissimo viene diviso tra le frasi.
        let single = (1...200).map { "Frase \($0) del discorso." }.joined(separator: " ")
        let pieces = TextReviser.chunks(of: single, maxLength: 500)
        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.count <= 500 && $0.hasSuffix(".") })
        #expect(words(pieces.joined(separator: " ")) == words(single))
    }

    @Test("Tutto con il primo servizio quando funziona")
    func firstProvider() async throws {
        let first = FakeService(.openAI), second = FakeService(.deepSeek)
        let outcome = try await TextReviser(steps: [first.step, second.step], style: .light).revise("ciao. come va?")
        #expect(outcome.text == "CIAO. COME VA?")
        #expect(outcome.providers == [.openAI])
        #expect(outcome.skipped.isEmpty)
        #expect(second.calls.withLock { $0 } == 0)
    }

    @Test("Credito finito a metà: il resto passa al servizio successivo, che lo tiene fino alla fine")
    func fallback() async throws {
        let first = FakeService(.openAI, failures: [nil, .noCredit])
        let second = FakeService(.deepSeek)
        let reviser = TextReviser(steps: [first.step, second.step], style: .light)
        let progress = Mutex<[RevisionProvider]>([])
        let outcome = try await reviser.revise(Self.longText) { _, provider in
            progress.withLock { $0.append(provider) }
        }

        #expect(outcome.text == Self.normalized(Self.longText).uppercased())
        #expect(outcome.providers == [.openAI, .deepSeek])
        #expect(outcome.skipped == [.init(provider: .openAI, reason: "credito esaurito")])
        // Dopo l'errore OpenAI non viene più chiamato.
        #expect(first.calls.withLock { $0 } == 2)
        #expect(progress.withLock { $0.first } == .openAI)
        #expect(progress.withLock { $0.last } == .deepSeek)
    }

    @Test("Una risposta troppo corta conta come errore")
    func suspicious() async throws {
        let summarizer = RevisionStep(provider: .gemini) { _, _ in "Riassunto." }
        let honest = FakeService(.anthropic)
        let outcome = try await TextReviser(steps: [summarizer, honest.step], style: .light)
            .revise("Un testo abbastanza lungo da non poter diventare una parola sola.")
        #expect(outcome.providers == [.anthropic])
        #expect(outcome.skipped.first?.reason == RevisionError.suspiciousOutput.localizedDescription)
    }

    @Test("Se falliscono tutti, l'errore elenca i motivi")
    func allFail() async throws {
        let reviser = TextReviser(
            steps: [FakeService(.openAI, failures: [.invalidKey]).step, FakeService(.deepSeek, failures: [.noCredit]).step],
            style: .light
        )
        await #expect(throws: RevisionFailure(skipped: [
            .init(provider: .openAI, reason: "chiave non valida"),
            .init(provider: .deepSeek, reason: "credito esaurito"),
        ])) {
            try await reviser.revise("ciao")
        }
    }

    @Test("Annullare ferma tutto senza provare gli altri servizi")
    func cancellation() async throws {
        let slow = RevisionStep(provider: .openAI) { text, _ in
            try await Task.sleep(for: .seconds(30))
            return text
        }
        let other = FakeService(.deepSeek)
        let task = Task { try await TextReviser(steps: [slow, other.step], style: .light).revise("ciao") }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(other.calls.withLock { $0 } == 0)
    }

    /// Il testo come lo ricompone la revisione: paragrafi separati da una riga vuota.
    static func normalized(_ text: String) -> String {
        text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n\n")
    }
}

@MainActor
@Suite("Impostazioni della revisione")
struct RevisionSettingsTests {
    /// Portachiavi finto che ricorda le chiavi tra una lettura e l'altra.
    final class Keys: Sendable {
        let stores: [RevisionProvider: InMemorySecretStore]
        init(_ initial: [RevisionProvider: String] = [:]) {
            stores = Dictionary(uniqueKeysWithValues: RevisionProvider.allCases.map { ($0, InMemorySecretStore(initial[$0])) })
        }
        func store(_ provider: RevisionProvider) -> any SecretStore { stores[provider]! }
    }

    func makeSettings(
        defaults: UserDefaults = UserDefaults(suiteName: "sbobina.revision.\(UUID().uuidString)")!,
        keys: Keys = Keys(),
        handler: StubProtocol.Handler? = nil
    ) -> RevisionSettings {
        let server = handler.map { StubProtocol.server($0) }
        return RevisionSettings(
            defaults: defaults,
            secrets: { keys.store($0) },
            makeClient: { provider, key, model, _ in
                RevisionClient(provider: provider, apiKey: key, model: model, baseURL: server?.baseURL, session: server?.session ?? .shared)
            }
        )
    }

    @Test("Ordine, modelli e interruttore restano tra un avvio e l'altro")
    func persistence() {
        let defaults = UserDefaults(suiteName: "sbobina.revision.\(UUID().uuidString)")!
        let settings = makeSettings(defaults: defaults)
        #expect(settings.order == RevisionProvider.allCases)
        #expect(!settings.isEnabled)

        settings.setEnabled(true)
        settings.setStyle(.fluent)
        settings.move(.deepSeek, by: -1)
        settings.move(.deepSeek, by: -1)
        settings.move(.deepSeek, by: -1)
        settings.move(.deepSeek, by: -1) // già in cima: niente da fare
        settings.setModel("  gpt-6-luna ", for: .openAI)

        let reloaded = makeSettings(defaults: defaults)
        #expect(reloaded.isEnabled)
        #expect(reloaded.style == .fluent)
        #expect(reloaded.order == [.deepSeek, .openAI, .anthropic, .gemini, .ollama])
        #expect(reloaded.model(for: .openAI) == "gpt-6-luna")
        #expect(reloaded.model(for: .gemini) == RevisionProvider.gemini.defaultModel)

        reloaded.setModel("", for: .openAI)
        #expect(reloaded.model(for: .openAI) == RevisionProvider.openAI.defaultModel)
    }

    @Test("Ollama: acceso, indirizzo e modello scelto restano; senza modello non è pronto")
    func ollamaSettings() async throws {
        let defaults = UserDefaults(suiteName: "sbobina.revision.\(UUID().uuidString)")!
        let settings = makeSettings(defaults: defaults) { request in
            #expect(request.url?.path() == "/api/tags")
            return (200, #"{"models":[{"name":"qwen:7b"},{"name":"gemma4:latest"}]}"#)
        }
        settings.setEnabled(true)
        #expect(settings.ollamaURL.absoluteString == "http://localhost:11434")
        #expect(!settings.isReady(.ollama))

        // Senza modello scelto prende il primo installato.
        settings.setOllamaEnabled(true)
        for _ in 0..<200 where settings.ollamaStatus == .loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(settings.ollamaModels.map(\.name) == ["gemma4:latest", "qwen:7b"])
        #expect(settings.model(for: .ollama) == "gemma4:latest")
        #expect(settings.isReady(.ollama))
        #expect(settings.activeProviders == [.ollama])
        #expect(settings.makeReviser()?.steps.map(\.provider) == [.ollama])

        #expect(!settings.setOllamaAddress("ftp://altro"))
        #expect(settings.setOllamaAddress(" 192.168.1.20:11434/ "))
        #expect(settings.ollamaURL.absoluteString == "http://192.168.1.20:11434")
        settings.setModel("qwen:7b", for: .ollama)

        let reloaded = makeSettings(defaults: defaults)
        #expect(reloaded.isOllamaEnabled)
        #expect(reloaded.ollamaURL.absoluteString == "http://192.168.1.20:11434")
        #expect(reloaded.model(for: .ollama) == "qwen:7b")

        // Indirizzo vuoto: torna a quello predefinito.
        #expect(reloaded.setOllamaAddress(""))
        #expect(defaults.string(forKey: "revisionOllamaURL") == nil)
        reloaded.setOllamaEnabled(false)
        #expect(!reloaded.isReady(.ollama))
    }

    @Test("Un ordine salvato da una versione con meno servizi si completa da solo")
    func incompleteOrder() {
        let defaults = UserDefaults(suiteName: "sbobina.revision.\(UUID().uuidString)")!
        defaults.set(["gemini", "gemini", "sconosciuto"], forKey: "revisionOrder")
        #expect(makeSettings(defaults: defaults).order == [.gemini, .openAI, .anthropic, .deepSeek, .ollama])
    }

    @Test("Senza interruttore o senza chiavi non c'è niente da usare")
    func reviserAvailability() {
        let keys = Keys([.deepSeek: "sk-ds", .gemini: "AIza"])
        let settings = makeSettings(keys: keys)
        #expect(settings.makeReviser() == nil)
        #expect(!settings.isMissingProviders)

        settings.setEnabled(true)
        settings.move(.gemini, by: -1)
        #expect(settings.activeProviders == [.gemini, .deepSeek])
        #expect(settings.makeReviser()?.steps.map(\.provider) == [.gemini, .deepSeek])

        settings.removeKey(for: .gemini)
        settings.removeKey(for: .deepSeek)
        #expect(settings.makeReviser() == nil)
        #expect(settings.isMissingProviders)
        #expect(keys.stores[.deepSeek]?.read() == nil)
    }

    @Test("Salvare una chiave la verifica subito")
    func saveAndVerify() async throws {
        let keys = Keys()
        let settings = makeSettings(keys: keys) { request in
            request.value(forHTTPHeaderField: "Authorization") == "Bearer buona"
                ? (200, #"{"data":[]}"#)
                : (401, #"{"error":{"message":"Incorrect API key"}}"#)
        }
        settings.saveKey(" buona \n", for: .openAI)
        #expect(settings.keyHint(.openAI) == "uona")
        #expect(keys.stores[.openAI]?.read() == "buona")
        for _ in 0..<200 where settings.keyChecks[.openAI] == .checking {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(settings.keyChecks[.openAI] == .valid)

        settings.saveKey("sbagliata", for: .openAI)
        for _ in 0..<200 where settings.keyChecks[.openAI] == .checking {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(settings.keyChecks[.openAI] == .failed("chiave non valida"))
    }

    @Test("Un indirizzo di sviluppo è accettato solo se locale")
    func developmentURL() {
        let defaults = UserDefaults(suiteName: "sbobina.revision.\(UUID().uuidString)")!
        #expect(RevisionSettings.developmentBaseURL(from: defaults) == nil)
        defaults.set("https://example.com", forKey: "revisionBaseURL")
        #expect(RevisionSettings.developmentBaseURL(from: defaults) == nil)
        defaults.set("http://127.0.0.1:18767", forKey: "revisionBaseURL")
        #expect(RevisionSettings.developmentBaseURL(from: defaults)?.port == 18767)
    }
}

extension TextReviser: Equatable {
    public static func == (lhs: TextReviser, rhs: TextReviser) -> Bool {
        lhs.steps.map(\.provider) == rhs.steps.map(\.provider) && lhs.style == rhs.style
    }
}

@Suite("Saldo dei servizi di AI")
struct RevisionBalanceTests {
    @Test("Legge il saldo di DeepSeek, preferendo il dollaro")
    func parsesBalance() throws {
        let both = #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"110.00","granted_balance":"10.00","topped_up_balance":"100.00"},{"currency":"USD","total_balance":"8.42","granted_balance":"0.00","topped_up_balance":"8.42"}]}"#
        #expect(try RevisionClient.balance(from: Data(both.utf8))
            == ProviderBalance(balance: Balance(amount: 8.42, units: "usd"), isAvailable: true))

        let yuan = #"{"is_available":false,"balance_infos":[{"currency":"CNY","total_balance":"0.00","granted_balance":"0.00","topped_up_balance":"0.00"}]}"#
        #expect(try RevisionClient.balance(from: Data(yuan.utf8))
            == ProviderBalance(balance: Balance(amount: 0, units: "cny"), isAvailable: false))

        let empty = #"{"is_available":false,"balance_infos":[]}"#
        #expect(try RevisionClient.balance(from: Data(empty.utf8)).balance.amount == 0)
        #expect(throws: RevisionError.unexpectedResponse) { try RevisionClient.balance(from: Data("{}".utf8)) }
    }

    @Test("La richiesta va a /user/balance con la chiave; gli altri servizi non hanno un saldo da leggere")
    func request() async throws {
        let server = StubProtocol.server { request in
            #expect(request.url?.path() == "/user/balance")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-ds")
            return (200, #"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"3.50"}]}"#)
        }
        let client = RevisionClient(provider: .deepSeek, apiKey: "sk-ds", model: "m", baseURL: server.baseURL, session: server.session)
        #expect(try await client.balance().balance == Balance(amount: 3.5, units: "usd"))
        #expect(RevisionProvider.allCases.filter(\.reportsBalance) == [.deepSeek])
        #expect(RevisionProvider.allCases.allSatisfy { !$0.guide.isEmpty })
    }

    @MainActor
    @Test("Il saldo si aggiorna per i servizi con chiave, al massimo una volta al minuto")
    func refresh() async throws {
        let calls = Mutex(0)
        let server = StubProtocol.server { request in
            if request.url?.path() == "/user/balance" { calls.withLock { $0 += 1 } }
            return (200, #"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"5.00"}],"data":[]}"#)
        }
        let stores = Dictionary(uniqueKeysWithValues: RevisionProvider.allCases.map {
            ($0, InMemorySecretStore($0 == .deepSeek || $0 == .openAI ? "chiave" : nil))
        })
        let settings = RevisionSettings(
            defaults: UserDefaults(suiteName: "sbobina.balance.\(UUID().uuidString)")!,
            secrets: { stores[$0]! },
            makeClient: { provider, key, model, _ in RevisionClient(provider: provider, apiKey: key, model: model, baseURL: server.baseURL, session: server.session) }
        )

        settings.refreshBalances()
        #expect(settings.balances.isEmpty) // revisione spenta: niente richieste

        settings.setEnabled(true)
        for _ in 0..<200 where settings.balances[.deepSeek] == .loading {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(settings.balances[.deepSeek] == .value(ProviderBalance(balance: Balance(amount: 5, units: "usd"), isAvailable: true)))
        #expect(settings.balances[.openAI] == nil)

        settings.refreshBalances()
        try await Task.sleep(for: .milliseconds(50))
        #expect(calls.withLock { $0 } == 1)

        settings.removeKey(for: .deepSeek)
        #expect(settings.balances[.deepSeek] == nil)
    }
}
