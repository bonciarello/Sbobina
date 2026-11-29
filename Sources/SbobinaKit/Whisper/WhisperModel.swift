import Foundation

/// Servizio che trascrive i file.
public enum TranscriptionEngine: String, CaseIterable, Identifiable, Sendable {
    /// Nel cloud, con la chiave API di Deepgram.
    case deepgram
    /// Sul Mac, con whisper.cpp e un modello scaricato una volta sola.
    case whisper

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .deepgram: "Deepgram"
        case .whisper: "Whisper locale"
        }
    }
}

/// Qualità della trascrizione locale: ogni livello è un modello Whisper diverso.
/// I file sono quelli ufficiali di whisper.cpp su Hugging Face.
public enum WhisperModel: String, CaseIterable, Identifiable, Sendable {
    case rapida, bilanciata, accurata, massima

    public static let recommended: WhisperModel = .accurata

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .rapida: "Rapida"
        case .bilanciata: "Bilanciata"
        case .accurata: "Accurata"
        case .massima: "Massima"
        }
    }

    /// Nome del modello Whisper, per chi lo conosce.
    public var modelName: String {
        switch self {
        case .rapida: "base"
        case .bilanciata: "small"
        case .accurata: "large-v3-turbo"
        case .massima: "large-v3"
        }
    }

    /// Una riga che aiuta a scegliere.
    public var summary: String {
        switch self {
        case .rapida: "Bozze veloci, anche su Mac poco potenti."
        case .bilanciata: "Buona per audio puliti, ancora leggera."
        case .accurata: "Quasi come la massima, molto più veloce."
        case .massima: "La più precisa, ma lenta e pesante."
        }
    }

    public var fileName: String {
        switch self {
        case .rapida: "ggml-base.bin"
        case .bilanciata: "ggml-small.bin"
        case .accurata: "ggml-large-v3-turbo-q8_0.bin"
        case .massima: "ggml-large-v3.bin"
        }
    }

    /// Dimensione esatta del file, in byte.
    public var byteCount: Int64 {
        switch self {
        case .rapida: 147_951_465
        case .bilanciata: 487_601_967
        case .accurata: 874_188_075
        case .massima: 3_095_033_483
        }
    }

    /// SHA-256 pubblicato da Hugging Face: il file scaricato deve corrispondere.
    public var sha256: String {
        switch self {
        case .rapida: "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
        case .bilanciata: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"
        case .accurata: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1"
        case .massima: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"
        }
    }

    public var formattedSize: String {
        byteCount.formatted(.byteCount(style: .file))
    }

    /// Revisione fissa del repository: i file e le loro impronte non cambiano sotto i piedi.
    static let revision = "5359861c739e955e79d9a303bcbc70fb988958b1"
    public static let productionBaseURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp")!

    public func downloadURL(base: URL = WhisperModel.productionBaseURL) -> URL {
        base.appending(path: "resolve/\(Self.revision)/\(fileName)")
    }
}
