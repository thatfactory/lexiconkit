import GermanLexicon
import LexiconKit
import Testing

/// Checks overlapping senses without reading private data or a full dictionary.
struct GermanArticleTests {
    private let plural: [LexiconReading.Form] = [LexiconReading.Case.nominative, .accusative, .dative, .genitive].map {
        .init(number: .plural, grammaticalCase: $0)
    }

    /// Creates one synthetic sense with optional reviewed plural evidence.
    private func sense(_ gender: LexiconGrammaticalGender?, cue: Bool = false) -> LexiconReading.Sense {
        .init(
            value: .init(lemma: "Kunde", partOfSpeech: .noun, grammaticalGender: gender, glosses: []),
            cues: cue ? [.init(languageCode: "pt", text: "clientes", number: .plural)] : [])
    }

    private var readings: [LexiconReading] {
        let weak = [LexiconReading.Case.accusative, .dative, .genitive].map {
            LexiconReading.Form(number: .singular, grammaticalCase: $0)
        }
        return [
            .init(forms: weak + plural, senses: [sense(.masculine, cue: true), sense(.masculine)]),
            .init(forms: plural, senses: [sense(.feminine), sense(.feminine)]),
        ]
    }

    /// Verifies separate origins for number and display case.
    @Test func translationSuppliesNumberOnly() {
        let plain = GermanArticle.resolve(readings, filterByGloss: true)
        #expect(plain.status == .ambiguous)
        #expect(plain.number == .plural)
        #expect(plain.grammaticalCase == nil)
        #expect(plain.article == nil)
        let result = GermanArticle.resolve(readings, filterByGloss: true, standaloneNominative: true)
        #expect(result.numberSource == .reviewedTranslation)
        #expect(result.caseSource == .displayConvention)
        #expect(result.article == "die")
        #expect(result.candidateIndices == [0])
        #expect(readings[0].senses[0].value.grammaticalGender == .masculine)
    }

    /// Ensures missing and conflicting inputs never turn into articles.
    @Test func unresolvedAndConflictingInputs() {
        let raw = GermanArticle.resolve(readings)
        #expect(raw.candidateIndices == [0, 1, 2, 3])
        #expect(raw.article == nil)
        #expect(GermanArticle.resolve(readings, standaloneNominative: true).article == nil)
        #expect(GermanArticle.resolve([], filterByGloss: true).reason == .noTerm)
        #expect(GermanArticle.resolve([readings[1]], filterByGloss: true).reason == .noGlossEvidence)
        #expect(
            GermanArticle.resolve(readings, filterByGloss: true, numberHint: .singular).reason == .conflictingNumber)
        #expect(GermanArticle.resolve(readings, numberHint: .singular, caseHint: .nominative).status == .conflict)
        #expect(GermanArticle.resolve(readings, caseHint: .dative, standaloneNominative: true).status == .conflict)
        #expect(
            GermanArticle.resolve(readings + [.init(forms: [], senses: [sense(nil)])]).reason == .incompleteEvidence)
    }

    /// Checks singular and plural paths that happen to yield the same article.
    @Test func weakNounAndPluralKeepDistinctEvidence() {
        let singular = GermanArticle.resolve(readings, numberHint: .singular, caseHint: .accusative)
        let dative = GermanArticle.resolve(readings, numberHint: .plural, caseHint: .dative)
        #expect(singular.article == "den")
        #expect(singular.candidateIndices == [0, 1])
        #expect(dative.article == "den")
        #expect(dative.caseSource == .callerHint)
        #expect(dative.candidateIndices == [0, 1, 2, 3])
        let nominative = LexiconReading.Form(number: .singular, grammaticalCase: .nominative)
        let lemma = LexiconReading(forms: [nominative], senses: [sense(.masculine)])
        #expect(GermanArticle.resolve([lemma]).article == "der")
        #expect(GermanArticle.resolve([.init(forms: [nominative], senses: [sense(nil)])]).status == .unknown)
    }
}
