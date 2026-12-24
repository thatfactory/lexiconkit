import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Checks the production opt-in contract against full or isolated producer streams.
struct EquivalenceIntegrationTests {
    /// Exercise all installed rows reached by these controls, with both native packs, either or neither.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EQUIVALENTS_DIRECTORY"] != nil))
    func indexedProducerDistribution() throws {
        let root = URL(filePath: try #require(ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"]))
        let directory = URL(filePath: try #require(ProcessInfo.processInfo.environment["EQUIVALENTS_DIRECTORY"]))
        let native = URL(filePath: try #require(ProcessInfo.processInfo.environment["MORPHOLOGY_DIRECTORY"]))
        let model = try LexiconModel(
            contentsOf: root.appending(path: "German.lexicon"), manifestURL: root.appending(path: "manifest.json"),
            readingsURL: root.appending(path: "German.readings"), equivalentsDirectory: directory)
        let plain = try LexiconModel(
            contentsOf: root.appending(path: "German.lexicon"), manifestURL: root.appending(path: "manifest.json"),
            readingsURL: root.appending(path: "German.readings"))
        let packs = try ["en", "pt"].map { language in
            try LexiconMorphology(
                contentsOf: native.appending(path: "\(language).morphology"),
                manifestURL: native.appending(path: "\(language).json"), languageCode: language)
        }
        let cases = [
            ("Mädchen", "girl"), ("Mädchen", "girls"), ("Mädchen", "meninas"), ("Kunden", "Clientes"),
            ("Häuser", "bananas"), ("Füße", "feet"), ("Türen", "hinge"), ("Türen", "plane"),
            ("Türen", "doors"), ("Busse", "buses"), ("Handys", "cell phones"), ("Fenster", "janelas"),
        ]
        for indexes in [packs, [packs[0]], [packs[1]], []] {
            for (term, gloss) in cases {
                try compare(model: model, plain: plain, indexes: indexes, term: term, gloss: gloss)
            }
        }
        let metadata = try JSONDecoder().decode(
            Manifest.self, from: Data(contentsOf: directory.appending(path: "manifest.json")))
        if metadata.kinds.contains("englishHead") {
            try verifyEnglish(model, packs)
        }
        if metadata.kinds.contains("translation") {
            try verifyPortuguese(model, packs)
        }
        let unknown = try GermanInterpretation.resolve(in: model, term: "Xqvplun", gloss: "unknown", enriched: true)
        #expect(unknown.recommendation?.reason == .noTerm)
    }

    // MARK: - Private

    /// Select only the controls applicable to the isolated stream under test.
    private struct Manifest: Decodable {
        let kinds: [String]
    }

    /// The length unit never supplies the article for feet. Competing door and bus meanings stay visible.
    private func verifyEnglish(_ model: LexiconModel, _ packs: [LexiconMorphology]) throws {
        let feet = try GermanInterpretation.resolve(
            in: model, term: "Füße", gloss: "feet", languageCodes: ["en"],
            standaloneNominative: true, morphology: packs, enriched: true)
        #expect(feet.strength == .verified)
        #expect(feet.recommendation?.article == "die")
        #expect(
            feet.acceptedSenseReference
                == "canonical-sense-d0792e1f9be152881b5f9928af7e89cd48f633d534056e453612dd14cb731424")
        #expect(feet.proofs.contains { $0.relation == "restriction" && $0.number == .singular })
        for (term, gloss) in [("Busse", "buses"), ("Türen", "doors")] {
            let result = try GermanInterpretation.resolve(
                in: model, term: term, gloss: gloss, languageCodes: ["en"],
                standaloneNominative: true, morphology: packs, enriched: true)
            #expect(result.alignment == .ambiguous)
            #expect(result.alignedCandidateIndices.count == 2)
            #expect(result.strength != .verified)
        }
    }

    /// An inflected generic Portuguese equivalent requires explicit fallback on a Brazilian-only request.
    private func verifyPortuguese(_ model: LexiconModel, _ packs: [LexiconMorphology]) throws {
        let exact = try GermanInterpretation.resolve(
            in: model, term: "Zähne", gloss: "dentes", languageCodes: ["pt-BR"],
            standaloneNominative: true, morphology: packs, enriched: true)
        #expect(exact.alignment == .unverified)
        let preferred = try GermanInterpretation.resolve(
            in: model, term: "Zähne", gloss: "dentes", languageCodes: ["pt-BR"], fallbackToPortuguese: true,
            standaloneNominative: true, morphology: packs, enriched: true)
        #expect(preferred.alignment == .inflectedLemma)
        #expect(preferred.strength == .verified)
        #expect(preferred.usedFallback)
        #expect(preferred.recommendation?.article == "die")
        #expect(
            preferred.acceptedSenseReference
                == "canonical-sense-b9562a651d2a3485d0f83e8a4cabc1e73afc7c066a3cd344ab46e2fe3eac9c8e")
        #expect(preferred.proofs.first?.relation == "translation")
        #expect(preferred.proofs.first?.languageCode == "pt")
    }

    /// A staged pack must preserve absent-pack and independent results before it can extend the opt-in path.
    private func compare(
        model: LexiconModel, plain: LexiconModel, indexes: [LexiconMorphology], term: String, gloss: String
    ) throws {
        let control = try GermanInterpretation.resolve(
            in: plain, term: term, gloss: gloss, standaloneNominative: true, morphology: indexes)
        let unchanged = try GermanInterpretation.resolve(
            in: model, term: term, gloss: gloss, standaloneNominative: true, morphology: indexes)
        let absent = try GermanInterpretation.resolve(
            in: plain, term: term, gloss: gloss, standaloneNominative: true, morphology: indexes, enriched: true)
        let candidate = try GermanInterpretation.resolve(
            in: model, term: term, gloss: gloss, standaloneNominative: true, morphology: indexes, enriched: true)
        #expect(control == unchanged)
        #expect(control == absent)
        #expect(candidate.independent == control.independent)
        #expect(
            candidate.readings?.flatMap(\.senses).map(\.matchesWholeGloss)
                == control.readings?.flatMap(\.senses).map(\.matchesWholeGloss))
        if ["hinge", "plane", "bananas"].contains(gloss) {
            #expect(candidate.alignedCandidateIndices.isEmpty)
            #expect(candidate.strength != .verified)
        }
        if candidate.strength == .verified {
            #expect(candidate.alignedCandidateIndices.count == 1)
            #expect(candidate.recommendation?.candidateIndices == candidate.alignedCandidateIndices)
            #expect(candidate.recommendation?.grammaticalCase == .nominative)
            #expect(candidate.recommendation?.number != nil)
        }
        if candidate.proofs.contains(where: { $0.relation != "restriction" }) && candidate.strength == .verified {
            #expect(candidate.acceptedSenseReference != nil)
        }
    }
}
