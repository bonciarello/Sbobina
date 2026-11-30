import Foundation

/// Una versione pubblicata tra le release di GitHub, pronta da scaricare.
public struct AppRelease: Equatable, Sendable {
    public let version: AppVersion
    /// Pagina della release su GitHub, con le novità.
    public let pageURL: URL
    public let archiveURL: URL
    public let archiveSize: Int64
    /// Impronta SHA-256 dell'archivio calcolata da GitHub, in esadecimale minuscolo.
    public let sha256: String?
    /// File `.sha256` pubblicato accanto all'archivio, usato se GitHub non fornisce l'impronta.
    public let checksumURL: URL?

    public init(
        version: AppVersion,
        pageURL: URL,
        archiveURL: URL,
        archiveSize: Int64,
        sha256: String?,
        checksumURL: URL?
    ) {
        self.version = version
        self.pageURL = pageURL
        self.archiveURL = archiveURL
        self.archiveSize = archiveSize
        self.sha256 = sha256
        self.checksumURL = checksumURL
    }
}

public enum UpdateError: Error, Equatable, LocalizedError {
    case server(status: Int)
    case rateLimited
    case missingChecksum
    case corrupted
    case invalidArchive
    case wrongApp
    case untrustedSignature
    case translocated
    case notWritable

    public var errorDescription: String? {
        switch self {
        case .server(let status):
            "GitHub non risponde (errore \(status)). Riprova più tardi."
        case .rateLimited:
            "Troppi controlli in poco tempo. Riprova tra un'ora."
        case .missingChecksum:
            "La release non indica l'impronta del file, quindi non viene installata."
        case .corrupted:
            "Il file scaricato è danneggiato. Riprova."
        case .invalidArchive:
            "Nell'archivio scaricato non c'è Sbobina."
        case .wrongApp:
            "L'archivio contiene un'app diversa da quella attesa."
        case .untrustedSignature:
            "La nuova versione non ha la stessa firma di questa, quindi non viene installata."
        case .translocated:
            "Sposta Sbobina nella cartella Applicazioni, poi riprova."
        case .notWritable:
            "Non è possibile sostituire Sbobina in questa cartella. Scarica la nuova versione dalla pagina della release."
        }
    }
}

/// Legge l'ultima release pubblicata del repository di Sbobina.
public struct ReleaseFeed: Sendable {
    public static let productionURL = URL(string: "https://api.github.com")!
    public static let repository = "bonciarello/Sbobina"

    private let baseURL: URL
    private let repository: String
    private let session: URLSession

    public init(
        baseURL: URL = ReleaseFeed.productionURL,
        repository: String = ReleaseFeed.repository,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.repository = repository
        self.session = session
    }

    /// L'ultima release stabile con un archivio di Sbobina, oppure `nil` se non ce n'è.
    /// Bozze e versioni di prova sono escluse già da GitHub.
    public func latest() async throws -> AppRelease? {
        var request = URLRequest(url: baseURL.appending(path: "repos/\(repository)/releases/latest"))
        request.timeoutInterval = 30
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Sbobina", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300:
            return try Self.release(from: data)
        case 404:
            // Nessuna release pubblicata (o repository non visibile).
            return nil
        case 403, 429:
            let remaining = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            throw remaining == "0" || status == 429 ? UpdateError.rateLimited : UpdateError.server(status: status)
        default:
            throw UpdateError.server(status: status)
        }
    }

    static func release(from data: Data) throws -> AppRelease? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload = try decoder.decode(Payload.self, from: data)

        guard !payload.draft, !payload.prerelease,
              let version = AppVersion(payload.tagName),
              let archive = payload.assets.first(where: {
                  $0.name.hasPrefix("Sbobina") && $0.name.lowercased().hasSuffix(".zip")
              })
        else { return nil }

        let checksum = payload.assets.first { $0.name == archive.name + ".sha256" }
        return AppRelease(
            version: version,
            pageURL: payload.htmlUrl,
            archiveURL: archive.browserDownloadUrl,
            archiveSize: archive.size,
            sha256: archive.digest.flatMap(Self.sha256(fromDigest:)),
            checksumURL: checksum?.browserDownloadUrl
        )
    }

    /// GitHub scrive l'impronta come `sha256:<esadecimale>`.
    static func sha256(fromDigest digest: String) -> String? {
        let prefix = "sha256:"
        guard digest.lowercased().hasPrefix(prefix) else { return nil }
        return validHex(String(digest.dropFirst(prefix.count)))
    }

    /// Il file `.sha256` è l'uscita di `shasum -a 256`: impronta, spazi, nome del file.
    static func sha256(fromChecksumFile text: String) -> String? {
        text.split(whereSeparator: \.isWhitespace).first.flatMap { validHex(String($0)) }
    }

    private static func validHex(_ text: String) -> String? {
        let hex = text.lowercased()
        guard hex.count == 64, hex.allSatisfy(\.isHexDigit) else { return nil }
        return hex
    }

    private struct Payload: Decodable {
        let tagName: String
        let htmlUrl: URL
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let name: String
        let size: Int64
        let browserDownloadUrl: URL
        let digest: String?
    }
}
