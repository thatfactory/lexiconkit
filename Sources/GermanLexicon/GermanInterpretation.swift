public import LexiconKit

/// An opt-in interpretation that keeps a German analysis independent of meaning evidence.
public struct GermanInterpretation: Equatable, Sendable {
    /// The strongest sense link for the input, before checking form compatibility.
    public enum Alignment: String, Sendable {
        case ambiguous
        case notRequested
        case reviewedTranslation
        case unverified
        case wholeGloss
    }

    /// The scope of an article suggestion. Only a verified suggestion has one compatible sense link.
    public enum Strength: String, Sendable {
        case conditional
        case grammarOnly
        case none
        case verified
    }

    /// All original groups, annotated using the effective language filter. Nil means the companion is unavailable.
    public let readings: [LexiconReading]?
    /// German readings with caller hints and display convention, before applying translation evidence.
    public let independent: GermanArticle?
    /// The complete interpretation, including conflicts. Nil means the companion is unavailable.
    public let recommendation: GermanArticle?
    public let strength: Strength
    public let alignment: Alignment
    /// Indices into the complete ordered sense list, including any incompatible matches.
    public let alignedCandidateIndices: [Int]
    public let requestedLanguages: Set<String>
    public let effectiveLanguages: Set<String>
    public let usedFallback: Bool

    /// The origin of the final number, independent of the case decision.
    public var numberSource: String? {
        recommendation?.numberSource?.rawValue
    }

    /// Looks up the German term and applies the evidence policy without changing strict lookup behavior.
    public static func resolve(
        in model: LexiconModel, term: String, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false
    ) throws -> Self {
        let search =
            fallbackToPortuguese && languageCodes.contains("pt-BR") ? languageCodes.union(["pt"]) : languageCodes
        return try resolve(
            readings: model.readings(for: term, gloss: gloss, languageCodes: search),
            gloss: gloss, languageCodes: languageCodes, fallbackToPortuguese: fallbackToPortuguese,
            numberHint: numberHint, caseHint: caseHint, standaloneNominative: standaloneNominative)
    }

    /// Interprets already loaded groups. Supply all senses and matching cues including possible fallback languages.
    public static func resolve(
        readings: [LexiconReading]?, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false
    ) -> Self {
        let independent = readings.map {
            GermanArticle.resolve(
                $0, numberHint: numberHint, caseHint: caseHint, standaloneNominative: standaloneNominative)
        }
        let evidence = GlossEvidence(
            readings: readings ?? [], gloss: gloss, languages: languageCodes, fallback: fallbackToPortuguese)
        let recommendation: GermanArticle?
        if evidence.cueNumbers.count > 1 {
            recommendation = .abstain(.conflict, .conflictingNumber)
        } else if evidence.indices.isEmpty {
            recommendation = independent
        } else {
            recommendation = GermanArticle.resolve(
                evidence.readings, filterByGloss: true, numberHint: numberHint,
                caseHint: caseHint, standaloneNominative: standaloneNominative)
        }
        return Self(
            readings: readings == nil ? nil : evidence.readings,
            independent: independent, recommendation: recommendation,
            strength: recommendation?.article == nil ? .none : evidence.strength,
            alignment: evidence.alignment, alignedCandidateIndices: evidence.indices,
            requestedLanguages: languageCodes, effectiveLanguages: evidence.languages,
            usedFallback: languageCodes != evidence.languages)
    }
}
