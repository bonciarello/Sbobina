import Foundation
import Synchronization

/// Finto server HTTP: ogni test registra le proprie risposte su un host tutto suo,
/// così i test possono girare in parallelo senza disturbarsi.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (status: Int, body: String)
    typealias DataHandler = @Sendable (URLRequest) -> (status: Int, body: Data)

    private static let handlers = Mutex<[String: DataHandler]>([:])

    /// Restituisce l'indirizzo base e la sessione da passare a `DeepgramClient`.
    static func server(_ handler: @escaping Handler) -> (baseURL: URL, session: URLSession) {
        let server = dataServer { request in
            let (status, body) = handler(request)
            return (status, Data(body.utf8))
        }
        return (server.baseURL, URLSession(configuration: server.configuration))
    }

    /// Come `server`, per risposte binarie e per chi vuole la configurazione invece della sessione.
    static func dataServer(_ handler: @escaping DataHandler) -> (baseURL: URL, configuration: URLSessionConfiguration) {
        let host = "stub-\(UUID().uuidString.lowercased()).test"
        handlers.withLock { $0[host] = handler }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return (URL(string: "https://\(host)")!, configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host() else { return false }
        return handlers.withLock { $0[host] != nil }
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host(),
              let handler = Self.handlers.withLock({ $0[host] })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }

        let (status, body) = handler(request)
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

enum Fixtures {
    static let projects = #"{"projects":[{"project_id":"p-1","name":"Prova"}]}"#

    static func listen(transcript: String, paragraphs: String? = nil) -> String {
        let paragraphsJSON = paragraphs.map { #","paragraphs":{"transcript":\#(quoted($0))}"# } ?? ""
        return """
        {"metadata":{"duration":12.5},
         "results":{"channels":[{"detected_language":"it",
           "alternatives":[{"transcript":\(quoted(transcript)),"confidence":0.99\(paragraphsJSON)}]}]}}
        """
    }

    /// File WAV minimo: un secondo di silenzio a 8 kHz, mono, 16 bit.
    static func writeWAV(to url: URL) throws {
        let sampleRate: UInt32 = 8000
        let dataSize = sampleRate * 2
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8)); append(36 + dataSize)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16))
        append(UInt16(1)); append(UInt16(1)); append(sampleRate); append(sampleRate * 2)
        append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(dataSize)
        data.append(Data(count: Int(dataSize)))
        try data.write(to: url)
    }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "SbobinaTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func quoted(_ text: String) -> String {
        String(data: try! JSONEncoder().encode(text), encoding: .utf8)!
    }
}
