import Foundation

/// Servizio pronto da usare: chiave e modello già scelti.
public struct RevisionStep: Sendable {
    public let provider: RevisionProvider
    public let revise: @Sendable (String, RevisionStyle) async throws -> String

    public init(provider: RevisionProvider, revise: @escaping @Sendable (String, RevisionStyle) async throws -> String) {
        self.provider = provider
        self.revise = revise
    }
}

/// Esito della rilettura.
public struct RevisionOutcome: Equatable, Sendable {
    public let text: String
    /// Servizi che hanno effettivamente riletto almeno un pezzo, nell'ordine d'uso.
    public let providers: [RevisionProvider]
    /// Servizi scartati lungo la strada, con il motivo.
    public let skipped: [Skip]

    public struct Skip: Equatable, Sendable {
        public let provider: RevisionProvider
        public let reason: String
    }
}

/// Nessun servizio è riuscito a rileggere il testo.
public struct RevisionFailure: Error, Equatable, LocalizedError {
    public let skipped: [RevisionOutcome.Skip]

    public var errorDescription: String? {
        let reasons = skipped.map { "\($0.provider.label): \($0.reason)" }.joined(separator: "; ")
        return reasons.isEmpty ? "nessun servizio disponibile" : reasons
    }
}

/// Rilegge una trascrizione a pezzi, passando al servizio successivo quando uno non risponde.
public struct TextReviser: Sendable {
    public let steps: [RevisionStep]
    public let style: RevisionStyle

    /// Pezzi da circa 6.000 caratteri (un migliaio di parole): risposte rapide, avanzamento
    /// visibile, e un errore costa poco da ripetere con il servizio successivo.
    static let chunkLength = 6_000

    public init(steps: [RevisionStep], style: RevisionStyle) {
        self.steps = steps
        self.style = style
    }

    /// - Parameter onProgress: frazione di testo già riletta e servizio in uso.
    public func revise(
        _ text: String,
        onProgress: @escaping @Sendable (Double, RevisionProvider) -> Void = { _, _ in }
    ) async throws -> RevisionOutcome {
        let chunks = Self.chunks(of: text, maxLength: Self.chunkLength)
        let total = chunks.reduce(0) { $0 + $1.count }
        var done = 0
        var revised: [String] = []
        var used: [RevisionProvider] = []
        var skipped: [RevisionOutcome.Skip] = []
        // Un servizio che fallisce non viene più usato per questa trascrizione.
        var available = steps[...]

        for chunk in chunks {
            while true {
                guard let step = available.first else { throw RevisionFailure(skipped: skipped) }
                onProgress(Double(done) / Double(max(total, 1)), step.provider)
                do {
                    let result = try await step.revise(chunk, style)
                    try Task.checkCancellation()
                    guard Double(result.count) >= Double(chunk.count) * style.minimumLengthRatio else {
                        throw RevisionError.suspiciousOutput
                    }
                    revised.append(result)
                    if used.last != step.provider { used.append(step.provider) }
                    break
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    skipped.append(.init(provider: step.provider, reason: error.localizedDescription))
                    available = available.dropFirst()
                }
            }
            done += chunk.count
        }
        onProgress(1, used.last ?? steps.first?.provider ?? .openAI)
        return RevisionOutcome(text: revised.joined(separator: "\n\n"), providers: used, skipped: skipped)
    }

    // MARK: Pezzi

    /// Divide il testo tra un paragrafo e l'altro; un paragrafo troppo lungo tra una frase e
    /// l'altra; una frase troppo lunga tra una parola e l'altra.
    static func chunks(of text: String, maxLength: Int) -> [String] {
        let paragraphs = text
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let pieces = paragraphs.flatMap { split($0, maxLength: maxLength) }
        return pack(pieces, maxLength: maxLength, separator: "\n\n")
    }

    private static func split(_ paragraph: String, maxLength: Int) -> [String] {
        guard paragraph.count > maxLength else { return [paragraph] }

        var sentences: [String] = []
        paragraph.enumerateSubstrings(in: paragraph.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence = sentence?.trimmingCharacters(in: .whitespacesAndNewlines), !sentence.isEmpty {
                sentences.append(sentence)
            }
        }
        if sentences.isEmpty { sentences = [paragraph] }

        let pieces = sentences.flatMap { sentence -> [String] in
            guard sentence.count > maxLength else { return [sentence] }
            let words = sentence.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            return pack(words.flatMap { hardSplit($0, maxLength: maxLength) }, maxLength: maxLength, separator: " ")
        }
        return pack(pieces, maxLength: maxLength, separator: " ")
    }

    /// Solo per "parole" assurde, più lunghe di un pezzo intero.
    private static func hardSplit(_ word: String, maxLength: Int) -> [String] {
        guard word.count > maxLength else { return [word] }
        var result: [String] = []
        var rest = Substring(word)
        while !rest.isEmpty {
            result.append(String(rest.prefix(maxLength)))
            rest = rest.dropFirst(maxLength)
        }
        return result
    }

    /// Riunisce pezzi consecutivi finché stanno nella lunghezza massima.
    private static func pack(_ pieces: [String], maxLength: Int, separator: String) -> [String] {
        var result: [String] = []
        var current = ""
        for piece in pieces {
            if current.isEmpty {
                current = piece
            } else if current.count + separator.count + piece.count <= maxLength {
                current += separator + piece
            } else {
                result.append(current)
                current = piece
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
