import Foundation

/// Client minimo per le due cose che servono all'app:
/// trascrivere un file e leggere il credito residuo.
public struct DeepgramClient: Sendable {
    public static let productionURL = URL(string: "https://api.deepgram.com")!
    public static let model = "nova-3"

    private let apiKey: String
    private let baseURL: URL
    private let session: URLSession

    public init(
        apiKey: String,
        baseURL: URL = DeepgramClient.productionURL,
        session: URLSession = .shared
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.session = session
    }

    // MARK: Saldo

    /// Somma i saldi del progetto a cui appartiene la chiave.
    public func balance() async throws -> Balance {
        let projects: ProjectList = try await get("v1/projects")
        guard let project = projects.projects.first else { throw DeepgramError.noProject }

        let list: BalanceList = try await get("v1/projects/\(project.projectId)/balances")
        return Balance(
            amount: list.balances.reduce(0) { $0 + ($1.amount ?? 0) },
            units: list.balances.first?.units ?? "usd"
        )
    }

    // MARK: Trascrizione

    /// Carica il file e restituisce il testo.
    /// `onUploadProgress` riceve valori tra 0 e 1 da una coda in background.
    public func transcribe(
        fileURL: URL,
        contentType: String,
        language: TranscriptionLanguage,
        onUploadProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> Transcript {
        let request = listenRequest(contentType: contentType, language: language)
        let (data, response) = try await session.upload(
            for: request,
            fromFile: fileURL,
            delegate: UploadProgressDelegate(onUploadProgress)
        )
        try Self.validate(response, body: data)
        return try Self.transcript(from: data)
    }

    func listenRequest(contentType: String, language: TranscriptionLanguage) -> URLRequest {
        var components = URLComponents(
            url: baseURL.appending(path: "v1/listen"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "model", value: Self.model),
            URLQueryItem(name: "smart_format", value: "true"),
            URLQueryItem(name: "punctuate", value: "true"),
            URLQueryItem(name: "paragraphs", value: "true"),
            language.queryItem,
        ]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Finito il caricamento la connessione resta muta finché Deepgram elabora
        // (fino a 10 minuti): il timeout predefinito di 60 secondi la chiuderebbe.
        request.timeoutInterval = 15 * 60
        return request
    }

    static func transcript(from data: Data) throws -> Transcript {
        let response = try decode(ListenResponse.self, from: data)
        let channel = response.results.channels.first
        let alternative = channel?.alternatives.first
        // `paragraphs.transcript` è lo stesso testo già diviso in paragrafi.
        let text = (alternative?.paragraphs?.transcript ?? alternative?.transcript ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw DeepgramError.noSpeech }

        return Transcript(
            text: text,
            duration: response.metadata?.duration,
            detectedLanguage: channel?.detectedLanguage
        )
    }

    // MARK: Rete

    private func get<Response: Decodable>(_ path: String) async throws -> Response {
        var request = URLRequest(url: baseURL.appending(path: path))
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20

        let (data, response) = try await session.data(for: request)
        try Self.validate(response, body: data)
        return try Self.decode(Response.self, from: data)
    }

    private static func validate(_ response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw DeepgramError.unexpectedResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw DeepgramError.from(status: http.statusCode, body: body)
        }
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw DeepgramError.unexpectedResponse
        }
    }
}

// MARK: - Risposte JSON

private struct ProjectList: Decodable {
    struct Project: Decodable {
        var projectId: String
    }

    var projects: [Project]
}

private struct BalanceList: Decodable {
    struct Entry: Decodable {
        var amount: Double?
        var units: String?
    }

    var balances: [Entry]
}

private struct ListenResponse: Decodable {
    struct Metadata: Decodable {
        var duration: Double?
    }

    struct Results: Decodable {
        var channels: [Channel]
    }

    struct Channel: Decodable {
        var alternatives: [Alternative]
        var detectedLanguage: String?
    }

    struct Alternative: Decodable {
        var transcript: String
        var paragraphs: Paragraphs?
    }

    struct Paragraphs: Decodable {
        var transcript: String
    }

    var metadata: Metadata?
    var results: Results
}

// MARK: - Avanzamento del caricamento

private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let handler: @Sendable (Double) -> Void

    init(_ handler: @escaping @Sendable (Double) -> Void) {
        self.handler = handler
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        handler(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
    }
}
