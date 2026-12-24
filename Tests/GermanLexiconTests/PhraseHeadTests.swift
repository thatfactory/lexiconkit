import GermanLexicon
import LexiconKit
import Testing

/// A native noun can establish the number of a full gloss only in a supported construction.
struct PhraseHeadTests {
    private let packs: [LexiconMorphology]

    init() throws {
        let english = try MorphologyFixture(
            rows: """
                box\tbox\t1\t0\t0
                card\tcard\t1\t0\t0
                cards\tcard\t2\t0\t0
                sheep\tsheep\t3\t0\t0

                """)
        let portuguese = try MorphologyFixture(
            rows: """
                caixa\tcaixa\t1\t0\t0
                cartas\tcarta\t2\t0\t0
                jogo\tjogo\t1\t0\t0

                """, language: "pt")
        packs = try [english.open(), portuguese.open("pt")]
    }

    @Test func exactComplement() {
        // Given
        let phrase = "caixa de cartas"
        // When
        let result = check(phrase, language: "pt")
        let regional = check(phrase, language: "pt-BR")
        let optIn = check(phrase, language: "pt-BR", usage: true)
        // Then
        #expect(result.combined && result.grammar.number == .singular)
        #expect(result.paths.first?.phraseHead?.lemma == "caixa")
        #expect(result.paths.first?.phraseHead?.tokenIndex == 0)
        #expect(result.paths.first?.morphologyLanguage == nil)
        #expect(regional.translation == .unverified)
        #expect(optIn.paths.first?.phraseHead?.languageCode == "pt")
        #expect(optIn.regional == .explicitBR)
    }

    @Test func compoundNumber() {
        // Given
        let phrase = "card box"
        // When
        let result = check(phrase)
        let conflict = check(phrase, number: .plural)
        // Then
        #expect(result.combined && result.paths.first?.phraseHead?.tokenIndex == 1)
        #expect(result.paths.first?.expression == phrase)
        #expect(conflict.translation == .conflict && !conflict.combined)
        #expect(check("box of cards").combined)
        #expect(!check(phrase, target: "box").combined)
        #expect(!check(phrase, target: "card boxes").combined)
        #expect(!check(phrase, omit: true).combined)
    }

    @Test(arguments: ["box or cards", "card sheep", "cards box", "Box of cards", "box of cards.", "box of absent"])
    func incompleteOrUnsupported(_ phrase: String) {
        // Given, When
        let result = check(phrase)
        // Then
        #expect(result.translation == .unverified)
        #expect(result.paths.first?.phraseHead == nil)
    }

    private func check(
        _ phrase: String, language: String = "en", target: String? = nil, number: LexiconReading.Number = .singular,
        usage: Bool = false, omit: Bool = false
    ) -> GermanVerification {
        let reading = LexiconReading(
            forms: [.init(number: number, grammaticalCase: .nominative)],
            senses: [
                .init(
                    value: .init(
                        lemma: "Kasten", partOfSpeech: .noun, grammaticalGender: .masculine,
                        glosses: [.init(languageCode: language, text: phrase)]))
            ])
        return GermanVerification.resolve(
            readings: [reading], gloss: target ?? phrase, languageCodes: [language],
            regionalPolicy: usage ? .brazilianUsage : .upstreamOnly, standaloneNominative: true,
            morphology: omit ? [] : packs)
    }
}
