import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Verifies mapped row integrity and German interpretation with a compact native pack.
struct NativeEvidenceTests {
    private let fixture: MorphologyFixture
    private let readings: [LexiconReading]

    /// Models a German noun with two numbers and a second unrelated meaning.
    init() throws {
        fixture = try MorphologyFixture(
            rows: """
                child\tchild\t1\t0\t0
                children\tchild\t2\t0\t0
                children\tchilder\t2\t3\t0
                girl\tgirl\t1\t0\t0
                girls\tgirl\t2\t0\t0
                ice creams\tice cream\t2\t0\t0
                people\tpeople\t1\t0\t0
                people\tperson\t2\t0\t0
                person\tperson\t1\t0\t0
                sheep\tsheep\t3\t0\t0
                toothbrushes\ttoothbrush\t2\t0\t0

                """)
        let senses = ["maiden", "girl"].map { text in
            LexiconReading.Sense(
                value: .init(
                    lemma: "Mädchen", partOfSpeech: .noun, grammaticalGender: .neuter,
                    glosses: [.init(languageCode: "en", text: text)]))
        }
        readings = [
            .init(
                forms: [
                    .init(number: .singular, grammaticalCase: .nominative),
                    .init(number: .singular, grammaticalCase: .dative),
                    .init(number: .plural, grammaticalCase: .nominative),
                    .init(number: .plural, grammaticalCase: .accusative),
                ], senses: senses)
        ]
    }

    /// An exact key lookup retains alternatives, irregulars, rarity and source identifiers.
    @Test func normalizedNouns() throws {
        let index = try fixture.open()
        let children = index.lookup("  CHildRen  ")
        #expect(children.map(\.lemma) == ["child", "childer"])
        #expect(children.map(\.numbers) == [[.plural], [.plural]])
        #expect(children.last?.isRare == true)
        #expect(children.last?.isVariant == true)
        #expect(children.last?.sourceID == "test")
        #expect(index.lookup("child").first?.numbers == [.singular])
        #expect(index.lookup("sheep").first?.numbers == [.singular, .plural])
        #expect(index.lookup("ice\n   CREAMS").first?.lemma == "ice cream")
        #expect(index.lookup("TOOTHBRUSHES").first?.lemma == "toothbrush")
        #expect(index.lookup("toothbrush").isEmpty)
        #expect(index.lookup("children, offspring").isEmpty)
        #expect(index.lookup("girls'").isEmpty)
    }

    /// Inflected lemma links and direct whole matches must remain distinguishable.
    @Test func exactAndInflected() throws {
        let index = try fixture.open()
        let singular = GermanInterpretation.resolve(
            readings: readings, gloss: "girl", standaloneNominative: true, morphology: [index])
        let plural = GermanInterpretation.resolve(
            readings: readings, gloss: "girls", standaloneNominative: true, morphology: [index])
        #expect(singular.alignment == .wholeGloss)
        #expect(singular.recommendation?.article == "das")
        #expect(plural.alignment == .inflectedLemma)
        #expect(plural.alignedCandidateIndices == [1])
        #expect(plural.readings?.first?.senses.last?.matchesWholeGloss == false)
        #expect(plural.recommendation?.article == "die")
        #expect(plural.recommendation?.candidateIndices == [1])
        #expect(plural.numberSource == "nativeMorphology")
        #expect(plural.strength == .verified)
    }

    /// A native singular homograph cannot authorize a singular article for an unrelated plural link.
    @Test func onlyLinkedLemmaCanSupplyNumber() throws {
        let sense = LexiconReading.Sense(
            value: .init(
                lemma: "Person", partOfSpeech: .noun, grammaticalGender: .feminine,
                glosses: [.init(languageCode: "en", text: "person")]))
        let groups = [LexiconReading(forms: [.init(number: .singular, grammaticalCase: .nominative)], senses: [sense])]
        let result = GermanInterpretation.resolve(readings: groups, gloss: "people", morphology: [try fixture.open()])
        #expect(result.nativeCandidates.count == 2)
        #expect(result.alignment == .inflectedLemma)
        #expect(result.recommendation?.reason == .conflictingNumber)
        #expect(result.strength == .none)
    }

    /// The spelling shared by two languages must not transfer number across unrelated dictionary meanings.
    @Test func exactTranslationDoesNotBorrowForeignNumber() throws {
        let foreign = try MorphologyFixture(rows: "girl\tgirl\t2\t0\t0\n", language: "pt")
        let answer = GermanInterpretation.resolve(
            readings: readings, gloss: "girl", standaloneNominative: true, morphology: [try foreign.open("pt")])
        #expect(answer.nativeCandidates.count == 1)
        #expect(answer.alignment == .wholeGloss)
        #expect(answer.recommendation?.reason == .competingForms)
        #expect(answer.strength == .none)
    }

    /// A missing native head analysis leaves an exact gloss independent of an unrelated inflection.
    @Test func exactGlossWithUnrelatedPlural() throws {
        let index = try MorphologyFixture(rows: "new\tnew\t1\t0\t0\nnews\tnew\t2\t0\t0\n")
        let sense = LexiconReading.Sense(
            value: .init(
                lemma: "Nachricht", partOfSpeech: .noun, grammaticalGender: .feminine,
                glosses: [.init(languageCode: "en", text: "news")]))
        let groups = [LexiconReading(forms: [.init(number: .singular, grammaticalCase: .nominative)], senses: [sense])]
        let result = GermanInterpretation.resolve(readings: groups, gloss: "news", morphology: [try index.open()])
        #expect(result.nativeCandidates.first?.lemma == "new")
        #expect(result.recommendation == result.independent)
        #expect(result.numberSource == "sourceForm")
        #expect(result.alignment == .wholeGloss)
    }

    /// A plural-only analysis cannot establish a singular translation link.
    @Test func noInventedSingularTranslation() throws {
        let orphan = try MorphologyFixture(rows: "girls\tgirl\t2\t0\t0\n")
        let answer = GermanInterpretation.resolve(
            readings: readings, gloss: "girls", standaloneNominative: true, morphology: [try orphan.open()])
        #expect(answer.alignment == .unverified)
        #expect(answer.strength == .conditional)
        #expect(answer.recommendation?.article == "die")
    }

    /// An unrelated meaning can suggest number conditionally. Case always needs independent support.
    @Test func meaningAndNumberAreIndependent() throws {
        let index = try fixture.open()
        let plain = GermanInterpretation.resolve(readings: readings, gloss: "children", morphology: [index])
        #expect(plain.recommendation?.number == .plural)
        #expect(plain.recommendation?.grammaticalCase == nil)
        #expect(plain.strength == .none)
        let display = GermanInterpretation.resolve(
            readings: readings, gloss: "children", standaloneNominative: true, morphology: [index])
        #expect(display.recommendation?.article == "die")
        #expect(display.strength == .conditional)
        #expect(display.alignment == .unverified)
        let invalid = GermanInterpretation.resolve(
            readings: readings, gloss: "children", caseHint: .dative, morphology: [index])
        #expect(invalid.recommendation?.reason == .noMatchingForm)
        let conflict = GermanInterpretation.resolve(
            readings: readings, gloss: "girls", numberHint: .singular, morphology: [index])
        #expect(conflict.recommendation?.reason == .conflictingNumber)
    }

    /// Invariants, collisions, unsupported languages and unknown phrases cannot pick a number.
    @Test(arguments: ["sheep", "people", "unknown girls"])
    func preserveAmbiguity(_ text: String) throws {
        let answer = GermanInterpretation.resolve(
            readings: readings, gloss: text, standaloneNominative: true, morphology: [try fixture.open()])
        #expect(answer.recommendation == answer.independent)
        #expect(answer.recommendation?.reason == .competingForms)
    }

    /// A different or absent index restores the German-only result.
    @Test func noCrossLanguageSearch() throws {
        let answer = GermanInterpretation.resolve(
            readings: readings, gloss: "girls", languageCodes: ["zz"], standaloneNominative: true,
            morphology: [try fixture.open()])
        #expect(answer.nativeCandidates.isEmpty)
        #expect(answer.recommendation?.reason == .competingForms)
    }

    /// Digest-valid malformed records must fail before any query.
    @Test(arguments: [
        "a\ta\t1\t0\t1\n", "a\ta\t0\t0\t0\n", "a\ta\t1\t4\t0\n", "a\ta\t1\t0\t-1\n",
        "a\ta\t1\t0\t0\na\ta\t2\t0\t0\n",
        "a\tA\t1\t0\t0\n", "a\t\t1\t0\t0\n", "a\ta\t1\t0\t0\na\ta\t1\t0\t0\n",
        "b\tb\t1\t0\t0\na\ta\t1\t0\t0\n", "a\ta\t1\t0\t0\t0\n",
    ])
    func invalidRows(_ rows: String) throws {
        let malformed = try MorphologyFixture(rows: rows)
        #expect(throws: LexiconModelError.corruptArtifact("morphology-row")) { try malformed.open() }
    }

    /// Rejects missing files, swapped languages, unknown schema, inconsistent counts and damaged bytes.
    @Test func rejectsUntrustedInput() throws {
        #expect(throws: LexiconModelError.corruptArtifact("morphology-metadata")) { try fixture.open("pt") }
        let unsupported = try MorphologyFixture(rows: "a\ta\t1\t0\t0\n", version: 2)
        #expect(throws: LexiconModelError.unsupportedFormat(2)) { try unsupported.open() }
        let mismatch = try MorphologyFixture(rows: "a\ta\t1\t0\t0\n", count: 2)
        #expect(throws: LexiconModelError.corruptArtifact("morphology-count")) { try mismatch.open() }
        let missingTerminator = try MorphologyFixture(rows: "a\ta\t1\t0\t0")
        #expect(throws: LexiconModelError.corruptArtifact("morphology-terminator")) { try missingTerminator.open() }
        var data = try Data(contentsOf: fixture.index)
        data[data.count - 1] ^= 1
        try data.write(to: fixture.index)
        #expect(throws: LexiconModelError.corruptArtifact("morphology-checksum")) { try fixture.open() }
        data.replaceSubrange(12..<16, with: [255, 255, 255, 255])
        try data.write(to: fixture.index)
        #expect(throws: LexiconModelError.corruptArtifact("morphology-bounds")) { try fixture.open() }
        try FileManager.default.removeItem(at: fixture.index)
        #expect(throws: CocoaError.self) { try fixture.open() }
    }
}
