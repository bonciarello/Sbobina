import Foundation

public enum DeepgramError: Error, Equatable, Sendable {
    /// 401: la chiave non esiste o è stata revocata.
    case invalidKey
    /// 403: la chiave è valida ma non ha il permesso richiesto.
    case forbidden
    /// 402: credito esaurito.
    case insufficientCredits
    /// 413: file oltre il limite di 2 GB.
    case fileTooLarge
    /// 429: troppe richieste insieme.
    case rateLimited
    /// 504: l'elaborazione ha superato il tempo massimo.
    case timeout
    case server(status: Int, message: String?)
    case unexpectedResponse
    case noProject
    /// La risposta è arrivata ma non contiene parole.
    case noSpeech
}

extension DeepgramError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidKey:
            "Deepgram non riconosce la chiave API."
        case .forbidden:
            "La chiave API non ha i permessi per questa operazione."
        case .insufficientCredits:
            "Credito Deepgram esaurito."
        case .fileTooLarge:
            "File troppo grande: il limite di Deepgram è 2 GB."
        case .rateLimited:
            "Troppe richieste a Deepgram. Riprova tra poco."
        case .timeout:
            "Deepgram ha impiegato troppo tempo. Prova con un file più breve."
        case .server(let status, let message):
            if let message, !message.isEmpty {
                "Errore di Deepgram (\(status)): \(message)"
            } else {
                "Errore di Deepgram (\(status))."
            }
        case .unexpectedResponse:
            "Risposta di Deepgram non valida."
        case .noProject:
            "Nessun progetto Deepgram associato a questa chiave."
        case .noSpeech:
            "Nessun parlato rilevato nel file."
        }
    }
}

extension DeepgramError {
    /// Traduce una risposta HTTP non riuscita nell'errore corrispondente.
    static func from(status: Int, body: Data) -> DeepgramError {
        switch status {
        case 401: .invalidKey
        case 402: .insufficientCredits
        case 403: .forbidden
        case 413: .fileTooLarge
        case 429: .rateLimited
        case 504: .timeout
        default: .server(status: status, message: message(in: body))
        }
    }

    /// Deepgram usa due formati di errore: `err_msg` (storico) e `message`.
    private static func message(in body: Data) -> String? {
        struct Payload: Decodable {
            var errMsg: String?
            var message: String?
            var details: String?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let payload = try? decoder.decode(Payload.self, from: body) else { return nil }
        return payload.errMsg ?? payload.message ?? payload.details
    }
}
