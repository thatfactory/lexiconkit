import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Certifies a selected producer distribution alongside the unchanged German v4 base and companion.
struct MorphologyIntegrationTests {
    /// Exercises the public model entry point on real homographs, invariants and irregulars.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MORPHOLOGY_DIRECTORY"] != nil))
    func readProducerDistribution() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"])
        let folder = try #require(ProcessInfo.processInfo.environment["MORPHOLOGY_DIRECTORY"])
        let root = URL(filePath: directory)
        let native = URL(filePath: folder)
        let model = try LexiconModel(
            contentsOf: root.appending(path: "German.lexicon"), manifestURL: root.appending(path: "manifest.json"),
            readingsURL: root.appending(path: "German.readings"))
        let indexes = try ["en", "pt"].map { language in
            try LexiconMorphology(
                contentsOf: native.appending(path: "\(language).morphology"),
                manifestURL: native.appending(path: "\(language).json"), languageCode: language)
        }
        let english = indexes[0]
        let portuguese = indexes[1]
        #expect(english.lookup("children").contains { $0.lemma == "child" && $0.numbers.contains(.plural) })
        #expect(portuguese.lookup("CA\u{303}ES").contains { $0.lemma == "cão" && $0.numbers.contains(.plural) })
        #expect(Set(english.lookup("sheep").flatMap(\.numbers)) == [.singular, .plural])
        #expect(Set(portuguese.lookup("lápis").flatMap(\.numbers)) == [.singular, .plural])

        /// Runs each question with both installed languages but an explicit filter.
        func interpret(_ term: String, _ gloss: String, _ language: String) throws -> GermanInterpretation {
            try GermanInterpretation.resolve(
                in: model, term: term, gloss: gloss, languageCodes: [language], fallbackToPortuguese: true,
                standaloneNominative: true, morphology: indexes)
        }
        let dogs = try interpret("Hunde", "cães", "pt")
        #expect(dogs.independent?.status == .ambiguous)
        #expect(dogs.readings?.first?.forms.contains(.init(number: .singular, grammaticalCase: .dative)) == true)
        #expect(dogs.recommendation?.article == "die")
        #expect(dogs.strength == .conditional)
        #expect(try interpret("Hunde", "dogs", "en").recommendation?.article == "die")
        #expect(try interpret("Hunde", "Cachorros", "pt-BR").usedFallback)
        #expect(try interpret("Mädchen", "girl", "en").recommendation?.article == "das")
        let girls = try interpret("Mädchen", "girls", "en")
        #expect(girls.recommendation?.article == "die")
        #expect(girls.alignment == .inflectedLemma)
        #expect(girls.strength == .verified)
        #expect(try interpret("Mädchen", "meninas", "pt").recommendation?.article == "die")
        #expect(try interpret("Mädchen", "menina", "pt").recommendation?.article == "das")
        #expect(try interpret("Bücher", "livros", "pt").recommendation?.reason == .incompleteEvidence)
        #expect(try interpret("Haus", "houses", "en").recommendation?.reason == .conflictingNumber)
        #expect(try interpret("Häuser", "bananas", "en").strength == .conditional)
        #expect(try interpret("Kunden", "clientes", "pt-BR").strength == .verified)
        #expect(try interpret("Schafe", "sheep", "en").recommendation?.article == nil)
        #expect(try interpret("Stifte", "lápis", "pt").recommendation?.article == nil)
    }
}
