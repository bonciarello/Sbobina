import Foundation

/// Credito residuo del progetto Deepgram.
public struct Balance: Equatable, Sendable {
    public let amount: Double
    public let units: String

    public init(amount: Double, units: String) {
        self.amount = amount
        self.units = units
    }

    /// Testo da mostrare nell'interfaccia, nel formato della lingua di sistema.
    public var formatted: String {
        switch units.lowercased() {
        case "hour", "hours":
            "\(amount.formatted(.number.precision(.fractionLength(0...1)))) ore"
        case let code where code.count == 3:
            amount.formatted(.currency(code: code.uppercased()))
        default:
            "\(amount.formatted(.number.precision(.fractionLength(2)))) \(units)"
        }
    }
}

/// Risultato di una trascrizione.
public struct Transcript: Equatable, Sendable {
    public let text: String
    public let duration: TimeInterval?
    public let detectedLanguage: String?

    public init(text: String, duration: TimeInterval? = nil, detectedLanguage: String? = nil) {
        self.text = text
        self.duration = duration
        self.detectedLanguage = detectedLanguage
    }
}

/// Lingua dell'audio. Con `auto` è Deepgram a riconoscerla.
public enum TranscriptionLanguage: String, CaseIterable, Identifiable, Sendable {
    case auto, it, en, es, fr, de, pt

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: "Automatica"
        case .it: "Italiano"
        case .en: "Inglese"
        case .es: "Spagnolo"
        case .fr: "Francese"
        case .de: "Tedesco"
        case .pt: "Portoghese"
        }
    }

    var queryItem: URLQueryItem {
        switch self {
        case .auto: URLQueryItem(name: "detect_language", value: "true")
        default: URLQueryItem(name: "language", value: rawValue)
        }
    }
}
