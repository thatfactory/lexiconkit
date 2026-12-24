public import LexiconKit

/// An opt-in interpretation that keeps a German analysis independent of meaning evidence.
public struct GermanInterpretation: Equatable, Sendable {
    /// The strongest sense link for the input, before checking form compatibility.
    public enum Alignment: String, Sendable {
        case ambiguous
        case inflectedLemma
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

    /// One proof about a candidate from the optional index. A restriction can exclude but never identify a sense.
    public struct Proof: Equatable, Sendable {
        public let candidateIndex: Int
        public let canonicalReference: String
        public let languageCode: String
        public let relation: String
        public let path: String
        public let proofIDs: [String]
        public let number: LexiconReading.Number?
    }

    /// The matching evidence, including explicit restrictions that ruled out a competing sense.
    public let proofs: [Proof]
    /// The canonical ID of a uniquely supported indexed sense, when available.
    public let acceptedSenseReference: String?

    /// All original groups, annotated using the effective language filter. Nil means the companion is unavailable.
    public let readings: [LexiconReading]?
    /// German readings with caller hints and display convention, before applying translation evidence.
    public let independent: GermanArticle?
    /// The complete interpretation, including conflicts. Nil means the companion is unavailable.
    public let recommendation: GermanArticle?
    public let strength: Strength
    /// The original broad alignment category. Use `senseAlignment` to distinguish a direct indexed equivalent.
    public let alignment: Alignment
    /// The precise lexical relation for enhanced responses, preserving legacy names outside direct equivalents.
    public let senseAlignment: String
    /// Indices into the complete ordered sense list, after source restrictions and before caller constraints.
    public let alignedCandidateIndices: [Int]
    public let requestedLanguages: Set<String>
    public let effectiveLanguages: Set<String>
    public let usedFallback: Bool
    /// All native analyses in the effective languages. No sense alignment or German compatibility is implied.
    public let nativeCandidates: [LexiconMorphology.Candidate]

    /// The origin of the final number, independent of the case decision.
    public var numberSource: String? {
        guard let recommendation, recommendation.number != nil else {
            return nil
        }
        return recommendation.numberSource?.rawValue ?? "nativeMorphology"
    }

    /// Looks up the German term and applies the evidence policy without changing strict lookup behavior.
    public static func resolve(
        in model: LexiconModel, term: String, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false, morphology: [LexiconMorphology] = []
    ) throws -> Self {
        try resolve(
            in: model, term: term, gloss: gloss, languageCodes: languageCodes,
            fallbackToPortuguese: fallbackToPortuguese, numberHint: numberHint, caseHint: caseHint,
            standaloneNominative: standaloneNominative, morphology: morphology, enriched: false)
    }

    /// Set `enriched` to include indexed equivalents and explicit sense restrictions in interpretation.
    public static func resolve(
        in model: LexiconModel, term: String, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false, morphology: [LexiconMorphology] = [], enriched: Bool
    ) throws -> Self {
        let search =
            fallbackToPortuguese && languageCodes.contains("pt-BR") ? languageCodes.union(["pt"]) : languageCodes
        return try resolve(
            readings: model.readings(for: term, gloss: gloss, languageCodes: search),
            gloss: gloss, languageCodes: languageCodes, fallbackToPortuguese: fallbackToPortuguese,
            numberHint: numberHint, caseHint: caseHint, standaloneNominative: standaloneNominative,
            morphology: morphology, enriched: enriched)
    }

    /// Interprets already loaded groups. Supply all senses and matching cues including possible fallback languages.
    public static func resolve(
        readings: [LexiconReading]?, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false, morphology: [LexiconMorphology] = []
    ) -> Self {
        resolve(
            readings: readings, gloss: gloss, languageCodes: languageCodes,
            fallbackToPortuguese: fallbackToPortuguese, numberHint: numberHint, caseHint: caseHint,
            standaloneNominative: standaloneNominative, morphology: morphology, enriched: false)
    }

    /// Set `enriched` to include indexed equivalents and explicit sense restrictions in interpretation.
    public static func resolve(
        readings: [LexiconReading]?, gloss: String? = nil,
        languageCodes: Set<String> = ["en", "pt", "pt-BR"], fallbackToPortuguese: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false, morphology: [LexiconMorphology] = [], enriched: Bool
    ) -> Self {
        let independent = readings.map {
            GermanArticle.resolve(
                $0, numberHint: numberHint, caseHint: caseHint, standaloneNominative: standaloneNominative)
        }
        let evidence = GlossEvidence(
            readings: readings ?? [], gloss: gloss, languages: languageCodes, fallback: fallbackToPortuguese,
            morphology: morphology, enriched: enriched)
        let recommendation: GermanArticle?
        if evidence.allExcluded {
            recommendation = .abstain(.conflict, .conflictingNumber)
        } else if evidence.readings.isEmpty || (evidence.indices.isEmpty && evidence.nativeNumber == nil) {
            recommendation = independent
        } else if evidence.conflicts(with: numberHint) {
            recommendation = .abstain(.conflict, .conflictingNumber)
        } else {
            recommendation = GermanArticle.evaluate(
                evidence.applicableReadings, filterByGloss: !evidence.indices.isEmpty,
                selected: evidence.indices.isEmpty ? nil : Set(evidence.indices),
                nativeNumber: evidence.nativeNumber, numberHint: numberHint,
                caseHint: caseHint, standaloneNominative: standaloneNominative)
        }
        return Self(
            proofs: evidence.proofs,
            acceptedSenseReference: recommendation?.status == .resolved ? evidence.uniqueReference : nil,
            readings: readings == nil ? nil : evidence.readings,
            independent: independent, recommendation: recommendation,
            strength: recommendation?.article == nil ? .none : evidence.strength,
            alignment: evidence.alignment, senseAlignment: evidence.senseAlignment,
            alignedCandidateIndices: evidence.indices,
            requestedLanguages: languageCodes, effectiveLanguages: evidence.languages,
            usedFallback: languageCodes != evidence.languages, nativeCandidates: evidence.nativeCandidates)
    }
}
