import Foundation
import GermanLexicon
import LexiconKit
import Testing

struct ProducerExtensionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LEXICON_EXTENSION"] != nil))
    func addedThenWithdrawn() throws {
        // Given three freshly packed producer fixtures
        let root = URL(filePath: try #require(ProcessInfo.processInfo.environment["LEXICON_EXTENSION"]))
        for phase in ["before", "added", "withdrawn"] {
            let directory = root.appending(path: phase)
            let model = try LexiconModel(
                contentsOf: directory.appending(path: "German.lexicon"),
                manifestURL: directory.appending(path: "manifest.json"),
                readingsURL: directory.appending(path: "German.readings"))
            // When
            if phase == "before" {
                #expect(try model.lookup("Prüfboote") == .notFound)
                continue
            }
            let readings = try #require(
                try model.readings(for: "Prüfboote", gloss: "test boats", languageCodes: ["en"]))
            let result = GermanVerification.resolve(
                readings: readings, gloss: "test boats", languageCodes: ["en"],
                standaloneNominative: true)
            // Then
            #expect(result.grammar.number == .plural && result.grammar.article == "die")
            #expect(result.translation == (phase == "added" ? .supported : .unverified))
            #expect(result.combined == (phase == "added"))
        }
    }
}
