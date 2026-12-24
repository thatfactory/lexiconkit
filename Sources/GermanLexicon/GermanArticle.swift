public import LexiconKit

/// A conditional definite article for a German surface form. Candidate indices refer to the unfiltered sense list.
public struct GermanArticle: Equatable, Sendable {
    /// Distinguishes missing evidence from alternatives and contradictions.
    public enum Status: String, Sendable {
        case ambiguous
        case conflict
        case resolved
        case unknown
    }

    /// The reason for issuing or withholding a definite article.
    public enum Reason: String, Sendable {
        case competingForms
        case conflictingConvention
        case conflictingNumber
        case incompleteEvidence
        case noGlossEvidence
        case noMatchingForm
        case noTerm
        case supportedForm
        case unknownGender
    }

    /// How one feature was selected from attested forms.
    public enum Source: String, Sendable {
        case callerHint
        case displayConvention
        case reviewedTranslation
        case sourceForm
    }

    public let status: Status
    public let reason: Reason
    public let candidateIndices: [Int]
    public let number: LexiconReading.Number?
    public let numberSource: Source?
    public let grammaticalCase: LexiconReading.Case?
    public let caseSource: Source?
    public let article: String?

    /// Filters attested forms. Hints constrain the answer without establishing a fact about a sentence.
    /// Set `filterByGloss` when the reader annotated the senses with a caller-supplied gloss.
    public static func resolve(
        _ readings: [LexiconReading], filterByGloss: Bool = false,
        numberHint: LexiconReading.Number? = nil, caseHint: LexiconReading.Case? = nil,
        standaloneNominative: Bool = false
    ) -> Self {
        evaluate(
            readings, filterByGloss: filterByGloss, selected: nil, nativeNumber: nil,
            numberHint: numberHint, caseHint: caseHint, standaloneNominative: standaloneNominative)
    }

    /// Shares form pair filtering with the independent interpretation without changing the strict policy.
    static func evaluate(
        _ readings: [LexiconReading], filterByGloss: Bool, selected: Set<Int>?, nativeNumber: LexiconReading.Number?,
        numberHint: LexiconReading.Number?, caseHint: LexiconReading.Case?, standaloneNominative: Bool
    ) -> Self {
        guard !readings.isEmpty else {
            return abstain(.unknown, .noTerm)
        }
        guard !standaloneNominative || caseHint == nil || caseHint == .nominative else {
            return abstain(.conflict, .conflictingConvention)
        }
        let candidates = readings.flatMap { reading in
            reading.senses.map { (sense: $0, forms: reading.forms) }
        }.enumerated().filter { index, item in
            selected?.contains(index) ?? (!filterByGloss || item.sense.matchesWholeGloss || !item.sense.cues.isEmpty)
        }
        guard !candidates.isEmpty else {
            return abstain(.unknown, .noGlossEvidence)
        }
        if let nativeNumber {
            let nouns = candidates.filter { $0.element.sense.value.partOfSpeech == .noun }
            if !nouns.isEmpty
                && nouns.allSatisfy({
                    !$0.element.forms.isEmpty && !$0.element.forms.contains { $0.number == nativeNumber }
                })
            {
                return abstain(.conflict, .conflictingNumber)
            }
        }
        var supported: [Candidate] = []
        var conflictingNumber = false
        for (index, item) in candidates {
            let cues = filterByGloss ? Set(item.sense.cues.map(\.number)) : []
            if let numberHint, !cues.isEmpty, !cues.contains(numberHint) {
                conflictingNumber = true
                continue
            }
            guard item.sense.value.partOfSpeech == .noun, !item.forms.isEmpty else {
                return abstain(.unknown, .incompleteEvidence)
            }
            for form in item.forms
            where (cues.isEmpty || cues.contains(form.number))
                && (nativeNumber == nil || form.number == nativeNumber)
                && (numberHint == nil || form.number == numberHint)
                && (caseHint == nil || form.grammaticalCase == caseHint)
            {
                supported.append(
                    Candidate(
                        index: index, form: form, gender: item.sense.value.grammaticalGender, hasCue: !cues.isEmpty))
            }
        }
        guard !supported.isEmpty else {
            return abstain(.conflict, conflictingNumber ? .conflictingNumber : .noMatchingForm)
        }
        // A display preference alone cannot disambiguate number.
        let useDisplay = standaloneNominative && Set(supported.map(\.form.number)).count == 1
        if useDisplay { supported.removeAll { $0.form.grammaticalCase != .nominative } }
        guard !supported.isEmpty else { return abstain(.conflict, .noMatchingForm) }
        let numbers = Set(supported.map(\.form.number))
        let cases = Set(supported.map(\.form.grammaticalCase))
        let number = numbers.count == 1 ? numbers.first : nil
        let grammaticalCase = cases.count == 1 ? cases.first : nil
        let articles = Set(supported.map(\.article))
        let article = number != nil && grammaticalCase != nil && articles.count == 1 ? articles.first ?? nil : nil
        let source: Source?
        if supported.allSatisfy(\.hasCue) {
            source = .reviewedTranslation
        } else if numberHint != nil {
            source = .callerHint
        } else {
            // GermanInterpretation supplies native provenance outside the original strict source vocabulary.
            source = nativeNumber == nil ? .sourceForm : nil
        }
        let caseSource: Source = useDisplay ? .displayConvention : (caseHint == nil ? .sourceForm : .callerHint)
        let unknownGender = articles.contains(nil) && number == .singular && grammaticalCase != nil
        return Self(
            status: article != nil ? .resolved : (unknownGender ? .unknown : .ambiguous),
            reason: article != nil ? .supportedForm : (unknownGender ? .unknownGender : .competingForms),
            candidateIndices: Set(supported.map(\.index)).sorted(),
            number: number, numberSource: number == nil ? nil : source,
            grammaticalCase: grammaticalCase, caseSource: grammaticalCase == nil ? nil : caseSource, article: article)
    }

    // MARK: - Abstention

    /// Withholds all derived claims when evidence is unavailable or incompatible.
    static func abstain(_ status: Status, _ reason: Reason) -> Self {
        Self(
            status: status, reason: reason, candidateIndices: [], number: nil, numberSource: nil,
            grammaticalCase: nil, caseSource: nil, article: nil)
    }

    // MARK: - Private

    /// One surviving source form paired with a candidate lemma gender.
    private struct Candidate {
        let index: Int
        let form: LexiconReading.Form
        let gender: LexiconGrammaticalGender?
        let hasCue: Bool

        var article: String? {
            if form.number == .plural {
                return switch form.grammaticalCase {
                case .accusative, .nominative: "die"
                case .dative: "den"
                case .genitive: "der"
                }
            }
            guard let gender else { return nil }
            return switch (gender, form.grammaticalCase) {
            case (.feminine, .accusative), (.feminine, .nominative): "die"
            case (.feminine, _), (.masculine, .nominative): "der"
            case (.masculine, .accusative): "den"
            case (_, .dative): "dem"
            case (_, .genitive): "des"
            case (.neuter, .accusative), (.neuter, .nominative): "das"
            }
        }
    }
}
