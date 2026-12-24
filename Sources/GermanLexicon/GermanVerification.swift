import Foundation
public import LexiconKit

/// Separate conclusions about an attested use, requested grammar and intended meaning.
public struct GermanVerification: Encodable, Equatable, Sendable {
    public enum Translation: String, Codable, Sendable { case conflict, notRequested, supported, unverified }
    public enum Sense: String, Codable, Sendable { case conflict, multiple, unique, unresolved }
    public enum Regional: String, Codable, Sendable {
        case explicitBR, genericFallback, genericOnly, reviewedForBrazil, unavailable
    }
    public enum Context: String, Codable, Sendable { case absent, corroborating, conflicting, inconclusive, narrowing }
    public enum Policy: String, Codable, Sendable { case brazilianUsage, upstreamOnly }
    public enum Reason: String, Codable, Sendable {
        case ambiguousGrammar, competingMeanings, conflictingConstraints, genericFallback, incompleteEvidence
        case missingLink, noTerm, numberConflict, regionalRestriction, selectedByCaller, unrepresentedGender,
            unsupportedContext
    }

    /// A complete tuple is required even if multiple paradigms have the same article.
    public struct Grammar: Encodable, Equatable, Sendable {
        public enum Status: String, Codable, Sendable { case ambiguous, conflict, incomplete, resolved }
        public let status: Status
        public let article, caseSource, numberSource, reason: String?
        public let number: LexiconReading.Number?
        public let grammaticalCase: LexiconReading.Case?

        init(_ value: GermanArticle, numberSource: String? = nil) {
            status = Status(rawValue: value.status.rawValue) ?? .incomplete
            article = value.article
            caseSource = value.caseSource?.rawValue
            self.numberSource = value.number == nil ? nil : (numberSource ?? value.numberSource?.rawValue)
            reason = value.reason.rawValue
            number = value.number
            grammaticalCase = value.grammaticalCase
        }
    }

    /// A lexical proof with the form evidence that was actually applied to it.
    public struct Path: Encodable, Equatable, Sendable {
        public enum Status: String, Codable, Sendable { case compatible, conflict, incomplete }
        public let candidateIndex: Int
        public let reference, languageCode, expression, relation: String
        public let canonicalReference, morphologyLanguage, lemma, domain, register: String?
        public let region: Regional
        public let proofIDs, rivals: [String]
        public let numbers: [LexiconReading.Number]
        public let status: Status
        public let phraseHead: PhraseHead?
    }

    public let translation: Translation
    public let sense: Sense
    public let regional: Regional
    public let context: Context
    public let german, grammar: Grammar
    public let combined: Bool
    public let uniqueReference, selectedReference, contextProofID: String?
    public let requestedLocales, effectiveLocales: [String]
    public let reasons: [Reason]
    public let claim: String
    /// Applicable outside readings are distinct from selectable packed candidates.
    public let competitors: [LexiconReading.Competitor]
    public let competitorCount: Int
    public let competitorsTruncated: Bool
    public let pathCount, candidateCount, retainedCount: Int
    public let paths: [Path]
    public let candidates, retained: [String]
    public let pathsTruncated, candidatesTruncated, retainedTruncated: Bool

    /// Evaluate all postings and apply independent output limits only after deciding.
    public static func resolve(
        readings: [LexiconReading], gloss: String?, languageCodes: Set<String>,
        fallbackToPortuguese: Bool = false, regionalPolicy: Policy = .upstreamOnly,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false,
        morphology: [LexiconMorphology] = [], example: GermanExample? = nil, selectedReference: String? = nil,
        limit: Int = .max
    ) -> Self {
        let request = VerificationRequest(
            gloss: gloss, languages: languageCodes, fallback: fallbackToPortuguese,
            policy: regionalPolicy, number: numberHint, grammaticalCase: caseHint, standalone: standaloneNominative,
            morphology: morphology)
        let candidates = readings.flatMap { reading in
            reading.senses.map { LexiconReading(forms: reading.forms, senses: [$0]) }
        }
        let references = candidates.enumerated().map { $0.element.senses[0].reference ?? "local:\($0.offset)" }
        let paths = candidates.enumerated().flatMap {
            request.paths($0.element, index: $0.offset, reference: references[$0.offset])
        }
        let competitors = request.competitors(readings)
        var german = Grammar(request.article(readings))
        if !competitors.isEmpty && german.status == .resolved {
            german = Grammar(.abstain(.ambiguous, .competingForms))
        }
        let before = request.prefer(paths)
        let context = VerificationContext(
            example: example, selection: selectedReference, candidates: candidates,
            references: references, paths: before, languages: languageCodes, gloss: gloss)
        let preferred = before.filter { context.selected == nil || context.selected == $0.reference }
        let supported = preferred.filter { $0.status == .compatible }
        let unresolved = preferred.filter { $0.status == .incomplete }
        let selectedGrammar: Grammar?
        if gloss == nil, let reference = context.selected, let index = references.firstIndex(of: reference) {
            selectedGrammar = Grammar(request.article([candidates[index]]))
        } else {
            selectedGrammar = nil
        }
        let conflict =
            context.outcome == .conflicting || (!preferred.isEmpty && supported.isEmpty && unresolved.isEmpty)
            || german.status == .conflict || selectedGrammar?.status == .conflict
        let translation: Translation =
            gloss == nil ? .notRequested : (conflict ? .conflict : (supported.isEmpty ? .unverified : .supported))
        let retained =
            gloss == nil
            ? references.indices.filter { context.selected == nil || context.selected == references[$0] }
            : Set((supported + unresolved).map(\.candidateIndex)).sorted()
        let rivals = preferred.contains { !$0.rivals.isEmpty }
        let sense: Sense
        if conflict {
            sense = .conflict
        } else if supported.isEmpty {
            sense = .unresolved
        } else if retained.count > 1 {
            sense = .multiple
        } else if !competitors.isEmpty
            || (context.cueID == nil && (rivals || !unresolved.isEmpty || candidates.count > 1))
        {
            sense = .unresolved
        } else {
            sense = .unique
        }
        var grammar =
            selectedGrammar ?? request.grammar(candidates, paths: supported, uncertain: unresolved, german: german)
        if !competitors.isEmpty && selectedReference == nil && grammar.status == .resolved && grammar.number != .plural
        {
            grammar = Grammar(.abstain(.ambiguous, .competingForms))
        }
        if context.selected == nil && request.unresolvedRival(candidates, paths: supported, grammar: grammar) {
            grammar = Grammar(.abstain(.ambiguous, .competingForms))
        }
        let combined = translation == .supported && grammar.status == .resolved
        let regional =
            [Regional.explicitBR, .reviewedForBrazil, .genericFallback, .genericOnly].first { kind in
                supported.contains { $0.region == kind }
            } ?? .unavailable
        var reasons: [Reason] = []
        if candidates.isEmpty { reasons.append(.noTerm) }
        if translation == .unverified { reasons.append(preferred.isEmpty ? .missingLink : .incompleteEvidence) }
        if selectedReference != nil { reasons.append(.selectedByCaller) }
        if context.outcome == .inconclusive { reasons.append(.unsupportedContext) }
        if conflict {
            reasons.append(
                german.status == .conflict || selectedGrammar?.status == .conflict || context.outcome == .conflicting
                    ? .conflictingConstraints : .numberConflict)
        }
        if regional == .genericFallback { reasons.append(.genericFallback) }
        if !competitors.isEmpty { reasons.append(.unrepresentedGender) }
        if rivals || retained.count > 1 { reasons.append(.competingMeanings) }
        if grammar.status == .ambiguous { reasons.append(.ambiguousGrammar) }
        let count = max(0, limit)
        return Self(
            translation: translation, sense: sense, regional: regional, context: context.outcome, german: german,
            grammar: grammar,
            combined: combined, uniqueReference: sense == .unique ? supported.first?.reference : nil,
            selectedReference: selectedReference == nil ? nil : context.selected, contextProofID: context.cueID,
            requestedLocales: languageCodes.sorted(), effectiveLocales: Set(preferred.map(\.languageCode)).sorted(),
            reasons: reasons,
            claim: combined
                ? "Attested use with display grammar"
                : (translation == .supported ? "Attested use only" : "No automatic translation"),
            competitors: Array(competitors.prefix(count)), competitorCount: competitors.count,
            competitorsTruncated: competitors.count > count,
            pathCount: paths.count, candidateCount: references.count, retainedCount: retained.count,
            paths: Array(paths.prefix(count)), candidates: Array(references.prefix(count)),
            retained: retained.prefix(count).map { references[$0] },
            pathsTruncated: paths.count > count, candidatesTruncated: references.count > count,
            retainedTruncated: retained.count > count)
    }
}
