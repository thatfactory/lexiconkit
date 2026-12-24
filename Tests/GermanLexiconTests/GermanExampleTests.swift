import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Byte ranges and contradictory context cannot grant authority.
struct GermanExampleTests {
    @Test func validatesOffsets() throws {
        // Given
        let text = "Häuser und Häuser"
        // When
        let example = try GermanExample(term: "Häuser", gloss: nil, german: text, germanSpan: 0..<7)
        // Then
        #expect(example.germanSpan == 0..<7)
        #expect(throws: GermanExample.ValidationError.invalidSpan) {
            _ = try GermanExample(term: "Häuser", gloss: nil, german: text, germanSpan: 0..<2)
        }
        #expect(throws: GermanExample.ValidationError.oversized) {
            _ = try GermanExample(term: "Häuser", gloss: nil, german: String(repeating: "ä", count: 1025))
        }
    }

    @Test func standaloneCannotConfirmObliqueOnlyPair() {
        // Given
        let sense = LexiconReading.Sense(
            value: .init(lemma: "Form", partOfSpeech: .noun, grammaticalGender: .feminine, glosses: []),
            cues: [.init(languageCode: "en", text: "form", number: .singular)])
        let group = LexiconReading(
            forms: [
                .init(number: .singular, grammaticalCase: .dative),
                .init(number: .plural, grammaticalCase: .nominative),
            ], senses: [sense])
        // When
        let result = GermanVerification.resolve(
            readings: [group], gloss: "form", languageCodes: ["en"], standaloneNominative: true)
        let oblique = GermanVerification.resolve(
            readings: [group], gloss: "form", languageCodes: ["en"], caseHint: .dative)
        // Then
        #expect(result.translation == .conflict && result.uniqueReference == nil && !result.combined)
        #expect(oblique.combined && oblique.grammar.article == "der")
    }
}
