import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Checks independent German analysis, exact language selection and uncertainty.
struct GermanInterpretationTests {
    private let plural = LexiconReading.Form(number: .plural, grammaticalCase: .nominative)
    private let singular = LexiconReading.Form(number: .singular, grammaticalCase: .nominative)

    /// Creates a compact posting with either, both or neither kind of sense evidence.
    private func group(
        _ forms: [LexiconReading.Form], glosses: [LexiconModelGloss] = [], cues: [LexiconReading.Cue] = []
    ) -> LexiconReading {
        let value = LexiconModelSense(
            lemma: "Kunde", partOfSpeech: .noun, grammaticalGender: .masculine, glosses: glosses)
        return .init(forms: forms, senses: [.init(value: value, cues: cues)])
    }

    /// Missing and unrecognized translations retain a form-only result without a sense claim.
    @Test func unverifiedMeaningsKeepGrammar() {
        let groups = [group([plural])]
        let absent = GermanInterpretation.resolve(readings: groups)
        let unmatched = GermanInterpretation.resolve(readings: groups, gloss: "Casas", languageCodes: ["pt"])
        #expect(absent.alignment == .notRequested)
        #expect(unmatched.alignment == .unverified)
        #expect(unmatched.strength == .grammarOnly)
        #expect(unmatched.recommendation?.article == "die")
        #expect(unmatched.recommendation == absent.independent)
        #expect(GermanArticle.resolve(groups, filterByGloss: true).reason == .noGlossEvidence)
    }

    /// Unknown terms, missing resources and incomplete homographs are different outcomes.
    @Test func preservesMissingEvidence() {
        #expect(GermanInterpretation.resolve(readings: nil).recommendation == nil)
        #expect(GermanInterpretation.resolve(readings: []).recommendation?.reason == .noTerm)
        let incomplete = GermanInterpretation.resolve(readings: [group([plural]), group([])], gloss: "books")
        #expect(incomplete.recommendation?.reason == .incompleteEvidence)
        #expect(incomplete.strength == .none)
    }

    /// Fallback is explicit, one-way and records which match supplied the number.
    @Test func genericCueRequiresExplicitFallback() {
        let groups = [
            group([]),
            group([singular, plural], cues: [.init(languageCode: "pt", text: "clientes", number: .plural)]),
        ]
        let strict = GermanInterpretation.resolve(readings: groups, gloss: "Clientes", languageCodes: ["pt-BR"])
        let result = GermanInterpretation.resolve(
            readings: groups, gloss: " Clientes ", languageCodes: ["pt-BR"], fallbackToPortuguese: true)
        #expect(!strict.usedFallback)
        #expect(strict.alignment == .unverified)
        #expect(result.usedFallback)
        #expect(result.requestedLanguages == ["pt-BR"])
        #expect(result.effectiveLanguages == ["pt"])
        #expect(result.alignment == .reviewedTranslation)
        #expect(result.alignedCandidateIndices == [1])
        #expect(result.recommendation?.candidateIndices == [1])
        #expect(result.independent?.reason == .incompleteEvidence)
        #expect(result.recommendation?.article == "die")
        #expect(result.numberSource == "reviewedTranslation")
        #expect(result.readings?[1].senses[0].matchesWholeGloss == false)
        #expect(result.readings?[1].senses[0].value.grammaticalGender == .masculine)
    }

    /// A Brazilian match suppresses fallback. Generic requests cannot select a Brazilian-only gloss.
    @Test func regionalAndGenericRemainDistinct() {
        let groups = [
            group([singular], glosses: [.init(languageCode: "pt-BR", text: "mar")]),
            group([plural], cues: [.init(languageCode: "pt", text: "mar", number: .plural)]),
        ]
        let result = GermanInterpretation.resolve(
            readings: groups, gloss: "MAR", languageCodes: ["pt-BR"], fallbackToPortuguese: true)
        #expect(!result.usedFallback)
        #expect(result.alignment == .wholeGloss)
        #expect(result.recommendation?.article == "der")
        let generic = GermanInterpretation.resolve(
            readings: [groups[0]], gloss: "mar", languageCodes: ["pt"], fallbackToPortuguese: true)
        #expect(generic.alignment == .unverified)
        #expect(!generic.usedFallback)
    }

    /// Cues and caller hints must agree even when the independent result has an article.
    @Test func conflictingInput() {
        let cues = [
            LexiconReading.Cue(languageCode: "pt", text: "clientes", number: .plural),
            LexiconReading.Cue(languageCode: "en", text: "clientes", number: .singular),
        ]
        let groups = [group([singular, plural], cues: cues)]
        let conflict = GermanInterpretation.resolve(readings: groups, gloss: "clientes")
        #expect(conflict.recommendation?.reason == .conflictingNumber)
        let hint = GermanInterpretation.resolve(
            readings: groups, gloss: "clientes", languageCodes: ["pt"], numberHint: .singular)
        #expect(hint.independent?.article == "der")
        #expect(hint.recommendation?.reason == .conflictingNumber)
        #expect(hint.strength == .none)
    }

    /// Neither a rarity flag nor a standalone convention excludes an alternative number.
    @Test func rareAlternativesRetainNumberAndCase() {
        let rare = LexiconReading.Form(number: .singular, grammaticalCase: .dative, isRare: true)
        let groups = [group([rare, plural])]
        let result = GermanInterpretation.resolve(readings: groups, gloss: "unknown", standaloneNominative: true)
        #expect(result.recommendation?.reason == .competingForms)
        let conflict = GermanInterpretation.resolve(readings: groups, caseHint: .dative, standaloneNominative: true)
        #expect(conflict.recommendation?.reason == .conflictingConvention)
    }
}

// MARK: - Compatibility

extension GermanInterpretationTests {
    /// Exercises the unmodified model against the strict and independent paths.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"] != nil))
    func germanV4Compatibility() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"])
        let root = URL(filePath: directory)
        let model = try LexiconModel(
            contentsOf: root.appending(path: "German.lexicon"), manifestURL: root.appending(path: "manifest.json"),
            readingsURL: root.appending(path: "German.readings"))
        let houses = try GermanInterpretation.resolve(
            in: model, term: "Häuser", gloss: "Casas", languageCodes: ["pt"], standaloneNominative: true)
        let children = try GermanInterpretation.resolve(
            in: model, term: "Kinder", gloss: "children", languageCodes: ["en"], standaloneNominative: true)
        let customers = try GermanInterpretation.resolve(
            in: model, term: "Kunden", gloss: "Clientes", languageCodes: ["pt-BR"], fallbackToPortuguese: true,
            standaloneNominative: true)
        #expect(houses.strength == .grammarOnly)
        #expect(houses.recommendation?.article == "die")
        #expect(children.strength == .grammarOnly)
        #expect(children.recommendation?.article == "die")
        let strictGroups = try #require(houses.readings)
        #expect(GermanArticle.resolve(strictGroups, filterByGloss: true, standaloneNominative: true).article == nil)
        #expect(customers.usedFallback)
        #expect(customers.strength == .verified)
        #expect(customers.recommendation?.article == "die")
        #expect(try GermanInterpretation.resolve(in: model, term: "Kunden").independent?.status == .ambiguous)
        #expect(try GermanInterpretation.resolve(in: model, term: "Bücher").independent?.reason == .incompleteEvidence)
    }
}
