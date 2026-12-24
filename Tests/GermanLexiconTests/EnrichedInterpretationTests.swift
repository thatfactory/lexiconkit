import GermanLexicon
import Testing

@testable import LexiconKit

/// Keeps the new opt-in policy separate from the strict and independent controls.
struct EnrichedInterpretationTests {
    private let singular = LexiconReading.Form(number: .singular, grammaticalCase: .nominative)
    private let plural = LexiconReading.Form(number: .plural, grammaticalCase: .nominative)

    /// Creates a single synthetic sense with two supporting proof IDs.
    private func group(
        _ forms: [LexiconReading.Form], _ gloss: String, _ expression: String? = nil,
        language: String = "en", number: LexiconReading.Number? = nil
    ) -> LexiconReading {
        let value = LexiconModelSense(
            lemma: "Wort", partOfSpeech: .noun, grammaticalGender: .neuter,
            glosses: [.init(languageCode: "en", text: gloss)])
        let rows: [LexiconReading.Equivalent] =
            expression.map {
                [
                    .init(
                        canonicalReference: gloss, languageCode: language, expression: $0,
                        kind: number != nil ? "restriction" : (language == "en" ? "englishHead" : "translation"),
                        proofIDs: ["first", "second"], number: number)
                ]
            } ?? []
        return .init(forms: forms, senses: [.init(value: value, matchesWholeGloss: false, cues: [], equivalents: rows)])
    }

    /// Competing senses block verification even when both support the same article or only one meets a hint.
    @Test func collisionsAcrossPaths() {
        let groups = [group([plural], "bus"), group([singular, plural], "bus (public transport)", "bus")]
        let previous = GermanInterpretation.resolve(readings: groups, gloss: "bus", numberHint: .plural)
        let result = GermanInterpretation.resolve(readings: groups, gloss: "bus", numberHint: .plural, enriched: true)
        #expect(previous.strength == .verified)
        #expect(result.independent == previous.independent)
        #expect(result.alignedCandidateIndices == [0, 1])
        #expect(result.alignment == .ambiguous)
        #expect(result.strength == .conditional)
        #expect(result.acceptedSenseReference == nil)
        #expect(result.recommendation?.article == "die")
        let singularOnly = GermanInterpretation.resolve(
            readings: groups, gloss: "bus", numberHint: .singular, enriched: true)
        #expect(singularOnly.recommendation?.candidateIndices == [1])
        #expect(singularOnly.strength == .conditional)
    }

    /// Multiple routes to a single sense never duplicate that candidate or replace raw annotations.
    @Test func repeatedProofs() {
        let groups = [group([plural], "bus", "bus")]
        let result = GermanInterpretation.resolve(readings: groups, gloss: "bus", enriched: true)
        #expect(result.alignment == .wholeGloss)
        #expect(result.alignedCandidateIndices == [0])
        #expect(result.proofs.first?.proofIDs == ["first", "second"])
        #expect(result.strength == .verified)
        #expect(result.acceptedSenseReference == "bus")
        let unknown = GermanInterpretation.resolve(readings: groups, gloss: "hinge", enriched: true)
        #expect(unknown.recommendation?.article == "die")
        #expect(unknown.strength == .grammarOnly)
        #expect(unknown.proofs.isEmpty)
    }

    /// A complete phrase survives case and whitespace normalization without matching its fragments.
    @Test func phraseAndNumber() throws {
        let native = try MorphologyFixture(rows: "cell phone\tcell phone\t1\t0\t0\ncell phones\tcell phone\t2\t0\t0\n")
        let groups = [group([singular, plural], "mobile phone, cell phone", "cell phone")]
        let direct = GermanInterpretation.resolve(readings: groups, gloss: "CELL  PHONE", enriched: true)
        #expect(direct.proofs.first?.path == "direct")
        #expect(direct.senseAlignment == "equivalent")
        #expect(direct.recommendation?.number == nil)
        #expect(direct.strength == .none)
        #expect(direct.readings?.first?.senses.first?.matchesWholeGloss == false)
        let fragment = GermanInterpretation.resolve(readings: groups, gloss: "phone", enriched: true)
        #expect(fragment.alignment == .unverified)
        let plural = GermanInterpretation.resolve(
            readings: groups, gloss: "cell PHONES",
            morphology: [try native.open()], enriched: true)
        #expect(plural.strength == .verified)
        #expect(plural.proofs.first?.path == "inflectedLemma")
        #expect(plural.proofs.first?.relation == "englishHead")
        #expect(plural.numberSource == "nativeMorphology")
        let impossible = GermanInterpretation.resolve(
            readings: groups, gloss: "cell phones", caseHint: .dative,
            morphology: [try native.open()], enriched: true)
        #expect(impossible.recommendation?.status == .conflict)
        #expect(impossible.acceptedSenseReference == nil)
    }

    /// Explicit sense scope can exclude the singular-only unit without discarding its raw evidence.
    @Test func senseRestriction() throws {
        let native = try MorphologyFixture(rows: "feet\tfoot\t2\t0\t0\nfoot\tfoot\t1\t0\t0\n")
        let groups = [
            group([singular, plural], "foot", "foot", number: .singular),
            group([singular, plural], "foot (body part)", "foot"),
        ]
        let result = GermanInterpretation.resolve(
            readings: groups, gloss: "feet", morphology: [try native.open()], enriched: true)
        #expect(result.alignedCandidateIndices == [1])
        #expect(result.acceptedSenseReference == "foot (body part)")
        #expect(result.proofs.map(\.relation) == ["restriction", "englishHead"])
        #expect(result.proofs.first?.number == .singular)
        #expect(result.readings?.first?.forms == [singular, plural])
        let hint = GermanInterpretation.resolve(readings: groups, gloss: "foot", numberHint: .plural, enriched: true)
        #expect(hint.alignment == .ambiguous)
        #expect(hint.strength == .conditional)
        let excluded = GermanInterpretation.resolve(
            readings: [group([plural], "foot", "foot", number: .singular)],
            gloss: "foot", enriched: true)
        #expect(excluded.recommendation?.status == .conflict)
        #expect(excluded.recommendation?.article == nil)
        #expect(excluded.independent?.article == "die")
    }

    /// Regional evidence blocks fallback even if it conflicts with a hint.
    @Test func regionalPriority() {
        let generic = group([plural], "mobile phone", "telefone móvel", language: "pt")
        let regional = group([singular], "cell phone", "telefone móvel", language: "pt-BR")
        let fallback = GermanInterpretation.resolve(
            readings: [generic], gloss: "telefone MÓVEL", languageCodes: ["pt-BR"],
            fallbackToPortuguese: true, enriched: true)
        #expect(fallback.usedFallback)
        #expect(fallback.strength == .verified)
        #expect(fallback.proofs.first?.languageCode == "pt")
        let conflict = GermanInterpretation.resolve(
            readings: [generic, regional], gloss: "telefone móvel", languageCodes: ["pt-BR"],
            fallbackToPortuguese: true, numberHint: .plural, enriched: true)
        #expect(!conflict.usedFallback)
        #expect(conflict.alignedCandidateIndices == [1])
        #expect(conflict.recommendation?.status == .conflict)
        let reverse = GermanInterpretation.resolve(
            readings: [regional], gloss: "telefone móvel", languageCodes: ["pt"],
            fallbackToPortuguese: true, enriched: true)
        #expect(reverse.alignment == .unverified)
        let accent = GermanInterpretation.resolve(readings: [generic], gloss: "telefone movel", enriched: true)
        #expect(accent.alignment == .unverified)
    }

    /// Every invariant retains both analyses. An unrelated plural for news cannot supply its number.
    @Test(arguments: ["news", "people", "sheep", "lápis"])
    func avoidBorrowingNumber(_ text: String) throws {
        let language = text == "lápis" ? "pt" : "en"
        let rows =
            switch text {
            case "news": "new\tnew\t1\t0\t0\nnews\tnew\t2\t0\t0\n"
            case "people": "people\tpeople\t1\t0\t0\npeople\tperson\t2\t0\t0\nperson\tperson\t1\t0\t0\n"
            default: "\(text)\t\(text)\t3\t0\t0\n"
            }
        let native = try MorphologyFixture(rows: rows, language: language)
        let groups = [group([singular, plural], "definition", text, language: language)]
        let result = GermanInterpretation.resolve(
            readings: groups, gloss: text, standaloneNominative: true,
            morphology: [try native.open(language)], enriched: true)
        #expect(result.recommendation?.number == nil)
        #expect(result.recommendation?.article == nil)
        #expect(result.strength == .none)
    }
}
