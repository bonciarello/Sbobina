import Foundation
import Testing
@testable import SbobinaKit

@Suite("Client Deepgram")
struct DeepgramClientTests {
    @Test("La richiesta di trascrizione porta chiave, tipo del file e parametri")
    func listenRequest() throws {
        let client = DeepgramClient(apiKey: "abc")
        let request = client.listenRequest(contentType: "audio/mpeg", language: .it)
        let url = try #require(request.url)
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)

        #expect(request.httpMethod == "POST")
        #expect(url.host() == "api.deepgram.com")
        #expect(url.path() == "/v1/listen")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Token abc")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "audio/mpeg")
        #expect(query.contains(URLQueryItem(name: "model", value: "nova-3")))
        #expect(query.contains(URLQueryItem(name: "smart_format", value: "true")))
        #expect(query.contains(URLQueryItem(name: "paragraphs", value: "true")))
        #expect(query.contains(URLQueryItem(name: "language", value: "it")))
        #expect(!query.contains { $0.name == "detect_language" })
        // Deve reggere i minuti di silenzio mentre Deepgram elabora.
        #expect(request.timeoutInterval >= 600)
    }

    @Test("Con lingua automatica chiede a Deepgram di riconoscerla")
    func automaticLanguage() throws {
        let request = DeepgramClient(apiKey: "abc").listenRequest(contentType: "audio/wav", language: .auto)
        let query = try #require(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems)

        #expect(query.contains(URLQueryItem(name: "detect_language", value: "true")))
        #expect(!query.contains { $0.name == "language" })
    }

    @Test("Preferisce il testo già diviso in paragrafi")
    func paragraphsPreferred() throws {
        let json = Fixtures.listen(transcript: "Uno. Due.", paragraphs: "\nUno.\n\nDue.")
        let transcript = try DeepgramClient.transcript(from: Data(json.utf8))

        #expect(transcript.text == "Uno.\n\nDue.")
        #expect(transcript.duration == 12.5)
        #expect(transcript.detectedLanguage == "it")
    }

    @Test("Senza paragrafi usa il testo semplice")
    func plainTranscript() throws {
        let transcript = try DeepgramClient.transcript(from: Data(Fixtures.listen(transcript: " Ciao a tutti. ").utf8))
        #expect(transcript.text == "Ciao a tutti.")
    }

    @Test("Un file senza parole è un errore, non un file vuoto")
    func silence() {
        #expect(throws: DeepgramError.noSpeech) {
            try DeepgramClient.transcript(from: Data(Fixtures.listen(transcript: "").utf8))
        }
    }

    @Test("Una risposta che non è JSON di Deepgram viene segnalata")
    func malformedResponse() {
        #expect(throws: DeepgramError.unexpectedResponse) {
            try DeepgramClient.transcript(from: Data("<html>".utf8))
        }
    }

    @Test("Carica il file e restituisce il testo")
    func transcribe() async throws {
        let server = StubProtocol.server { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path() == "/v1/listen")
            return (200, Fixtures.listen(transcript: "Buongiorno."))
        }
        let directory = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let audio = directory.appending(path: "voce.wav")
        try Fixtures.writeWAV(to: audio)

        let client = DeepgramClient(apiKey: "abc", baseURL: server.baseURL, session: server.session)
        let transcript = try await client.transcribe(fileURL: audio, contentType: "audio/wav", language: .auto)

        #expect(transcript.text == "Buongiorno.")
    }

    @Test("Il saldo è la somma dei saldi del progetto")
    func balance() async throws {
        let server = StubProtocol.server { request in
            switch request.url?.path() {
            case "/v1/projects":
                (200, Fixtures.projects)
            case "/v1/projects/p-1/balances":
                (200, #"{"balances":[{"balance_id":"a","amount":150.5,"units":"usd"},{"balance_id":"b","amount":36.92,"units":"usd"}]}"#)
            default:
                (404, "{}")
            }
        }
        let client = DeepgramClient(apiKey: "abc", baseURL: server.baseURL, session: server.session)
        let balance = try await client.balance()

        #expect(abs(balance.amount - 187.42) < 0.0001)
        #expect(balance.units == "usd")
    }

    @Test("Un progetto senza saldi vale zero")
    func emptyBalance() async throws {
        let server = StubProtocol.server { request in
            request.url?.path() == "/v1/projects" ? (200, Fixtures.projects) : (200, #"{"balances":[]}"#)
        }
        let client = DeepgramClient(apiKey: "abc", baseURL: server.baseURL, session: server.session)

        #expect(try await client.balance() == Balance(amount: 0, units: "usd"))
    }

    @Test("Gli errori HTTP diventano errori leggibili", arguments: [
        (401, DeepgramError.invalidKey),
        (402, .insufficientCredits),
        (403, .forbidden),
        (413, .fileTooLarge),
        (429, .rateLimited),
        (504, .timeout),
        (500, .server(status: 500, message: "Guasto interno")),
    ])
    func httpErrors(status: Int, expected: DeepgramError) async {
        let server = StubProtocol.server { _ in
            (status, #"{"err_code":"X","err_msg":"Guasto interno","request_id":"r"}"#)
        }
        let client = DeepgramClient(apiKey: "abc", baseURL: server.baseURL, session: server.session)

        await #expect(throws: expected) {
            try await client.balance()
        }
    }

    @Test("Il saldo è scritto nel formato della valuta")
    func balanceFormatting() {
        #expect(Balance(amount: 187.42, units: "usd").formatted.contains("187"))
        #expect(Balance(amount: 3, units: "hour").formatted == "3 ore")
    }
}
