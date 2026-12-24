import CryptoKit
import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// The meaning, form and locale axes must never substitute for one another.
struct GermanVerificationTests {
    @Test func multipleMeaningsSurvivePaging() {
        // Given
        let group = sample()
        // When
        let result = GermanVerification.resolve(
            readings: [group, group], gloss: "forms", languageCodes: ["en"], standaloneNominative: true, limit: 1)
        // Then
        #expect(result.translation == .supported)
        #expect(result.sense == .multiple)
        #expect(result.uniqueReference == nil)
        #expect(result.combined)
        #expect(result.grammar.article == "die")
        #expect(result.pathCount == 2)
        #expect(result.paths.count == 1)
        #expect(result.pathsTruncated && result.candidatesTruncated && result.retainedTruncated)
    }

    @Test func independentGrammarCannotSupplyMeaning() {
        // Given
        let group = sample()
        // When
        let unknown = GermanVerification.resolve(
            readings: [group], gloss: "absent", languageCodes: ["en"], numberHint: .plural, standaloneNominative: true)
        let noGloss = GermanVerification.resolve(readings: [group], gloss: nil, languageCodes: ["en"])
        let conflict = GermanVerification.resolve(
            readings: [group], gloss: "forms", languageCodes: ["en"], caseHint: .dative, standaloneNominative: true)
        // Then
        #expect(unknown.german.article == "die")
        #expect(unknown.translation == .unverified && !unknown.combined)
        #expect(noGloss.translation == .notRequested)
        #expect(conflict.translation == .conflict && !conflict.combined)
    }

    @Test func incompleteEvidenceBlocksDisplay() {
        // Given
        let group = sample()
        let incomplete = LexiconReading(forms: [], senses: group.senses)
        // When
        for groups in [[group, incomplete], [incomplete, group]] {
            let result = GermanVerification.resolve(
                readings: groups, gloss: "forms", languageCodes: ["en"], standaloneNominative: true)
            // Then
            #expect(result.translation == .supported)
            #expect(result.grammar.status == .incomplete)
            #expect(!result.combined)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["VERIFICATION_DIRECTORY"] != nil))
    func installedPilot() throws {
        // Given
        let env = ProcessInfo.processInfo.environment
        let root = URL(filePath: try #require(env["GERMAN_V4_DIRECTORY"]))
        let native = URL(filePath: try #require(env["MORPHOLOGY_DIRECTORY"]))
        let pack = URL(filePath: try #require(env["VERIFICATION_DIRECTORY"]))
        let digest = try #require(env["VERIFICATION_SHA256"])
        func open(_ pin: String) throws -> LexiconModel {
            try LexiconModel(
                contentsOf: root.appending(path: "German.lexicon"), manifestURL: root.appending(path: "manifest.json"),
                readingsURL: root.appending(path: "German.readings"),
                equivalentsDirectory: env["EQUIVALENTS_DIRECTORY"].map { URL(filePath: $0) },
                verificationDirectory: pack, verificationManifestSHA256: pin)
        }
        let model = try open(digest)
        let packs = try ["en", "pt"].map { language in
            try LexiconMorphology(
                contentsOf: native.appending(path: "\(language).morphology"),
                manifestURL: native.appending(path: "\(language).json"), languageCode: language)
        }
        // When
        for subset in [packs, [packs[0]], [packs[1]], []] {
            func check(
                _ term: String, _ gloss: String, _ fallback: Bool = false,
                _ policy: GermanVerification.Policy = .upstreamOnly
            ) throws -> GermanVerification {
                let readings = try #require(
                    try model.readings(for: term, gloss: gloss, languageCodes: ["pt-BR", "pt"]))
                return GermanVerification.resolve(
                    readings: readings, gloss: gloss, languageCodes: ["pt-BR"], fallbackToPortuguese: fallback,
                    regionalPolicy: policy, standaloneNominative: true, morphology: subset, limit: 1)
            }
            // Then
            let reviewed = try check("Häuser", "casas", false, .brazilianUsage)
            #expect(reviewed.combined && reviewed.regional == .reviewedForBrazil)
            #expect(reviewed.grammar.article == "die" && reviewed.grammar.caseSource == "displayConvention")
            #expect(reviewed.uniqueReference == nil)
            #expect(try check("Häuser", "casas").translation == .unverified)
            #expect(try check("Häuser", "bananas", true, .brazilianUsage).translation == .unverified)
            #expect(try check("Haus", "casas", true, .brazilianUsage).translation == .conflict)
            #expect(try check("Häuser", "casa", true, .brazilianUsage).translation == .conflict)
            let generic = try check("Häuser", "casas", true)
            #expect(generic.combined == subset.contains { $0.languageCode == "pt" })
            if generic.combined { #expect(generic.regional == .genericFallback) }
        }
        let actual = try #require(try model.readings(for: "Kunden", gloss: "customers", languageCodes: ["en"]))
        let english = GermanVerification.resolve(readings: actual, gloss: "customers", languageCodes: ["en"])
        #expect(english.paths.contains { $0.relation == "reviewedCue" && $0.proofIDs == ["v4:81110:cue:1"] })
        #expect(throws: LexiconModelError.self) { _ = try open("wrong") }
    }

    @Test func competingQualifiedHeadPreventsUnsafeDisplay() {
        // Given
        let forms = [LexiconReading.Form(number: .singular, grammaticalCase: .nominative)]
        let first = LexiconModelSense(lemma: "Form", partOfSpeech: .noun, grammaticalGender: .feminine, glosses: [])
        let second = LexiconModelSense(
            lemma: "Form", partOfSpeech: .noun, grammaticalGender: .masculine,
            glosses: [.init(languageCode: "en", text: "form (specialized)")])
        let linked = LexiconReading(
            forms: forms,
            senses: [.init(value: first, cues: [.init(languageCode: "en", text: "form", number: .singular)])])
        let rival = LexiconReading(forms: forms, senses: [.init(value: second)])
        // When
        for readings in [[linked, rival], [rival, linked]] {
            let result = GermanVerification.resolve(
                readings: readings, gloss: "form", languageCodes: ["en"], standaloneNominative: true)
            // Then
            #expect(result.translation == .supported && result.grammar.status == .ambiguous)
            #expect(!result.combined && result.uniqueReference == nil)
        }
    }

    @Test func outsideGenderCannotSupplyAnArticleOrTranslation() {
        // Given
        let value = LexiconModelSense(lemma: "Form", partOfSpeech: .noun, grammaticalGender: .feminine, glosses: [])
        let rival = LexiconReading.Competitor(
            lemma: "Form", lexemeIndex: 0, gender: .masculine,
            sourceID: "dewiktionary-fixture", recordSHA256: String(repeating: "a", count: 64), formIndex: 0)
        let sense = LexiconReading.Sense(
            value: value, matchesWholeGloss: false,
            cues: [
                .init(languageCode: "en", text: "form", number: .singular)
            ], equivalents: [], competitors: [rival])
        let group = LexiconReading(
            forms: [
                .init(number: .singular, grammaticalCase: .nominative),
                .init(number: .singular, grammaticalCase: .accusative),
            ], senses: [sense])
        // When
        let unknown = GermanVerification.resolve(
            readings: [group, group], gloss: "other", languageCodes: ["en"],
            standaloneNominative: true, limit: 0)
        let link = GermanVerification.resolve(
            readings: [group], gloss: "form", languageCodes: ["en"],
            standaloneNominative: true)
        let differentCase = GermanVerification.resolve(
            readings: [group], gloss: nil, languageCodes: ["en"],
            caseHint: .accusative)
        // Then
        #expect(unknown.competitorCount == 1 && unknown.competitorsTruncated && unknown.competitors.isEmpty)
        #expect(unknown.translation == .unverified && unknown.german.article == nil && unknown.grammar.article == nil)
        #expect(link.translation == .supported && !link.combined && link.uniqueReference == nil)
        #expect(link.reasons.contains(.unrepresentedGender) && link.competitors == [rival])
        #expect(differentCase.german.article == "die" && differentCase.competitors.isEmpty)
    }

    @Test func sameArticleDoesNotResolveNumber() {
        // Given
        let forms = [
            LexiconReading.Form(number: .singular, grammaticalCase: .nominative),
            LexiconReading.Form(number: .plural, grammaticalCase: .nominative),
        ]
        let group = LexiconReading(forms: forms, senses: sample().senses)
        // When
        let result = GermanVerification.resolve(
            readings: [group], gloss: nil, languageCodes: ["en"], standaloneNominative: true)
        // Then
        #expect(result.grammar.status != .resolved)
        #expect(result.grammar.number == nil)
    }

    @Test func callerSelectionKeepsOriginalGrammar() {
        // Given
        let first = sample()
        let other = LexiconReading(
            forms: [.init(number: .singular, grammaticalCase: .nominative)], senses: first.senses)
        // When
        let answer = GermanVerification.resolve(
            readings: [first, other], gloss: nil, languageCodes: ["en"], selectedReference: "local:1")
        let contradiction = GermanVerification.resolve(
            readings: [first, other], gloss: nil, languageCodes: ["en"], numberHint: .plural,
            selectedReference: "local:1")
        // Then
        #expect(answer.german.status == .ambiguous)
        #expect(answer.grammar.number == .singular && answer.selectedReference == "local:1")
        #expect(answer.translation == .notRequested && answer.uniqueReference == nil)
        #expect(contradiction.sense == .conflict && contradiction.grammar.status == .conflict)
    }

    // MARK: - Private

    private func sample() -> LexiconReading {
        let value = LexiconModelSense(lemma: "Form", partOfSpeech: .noun, grammaticalGender: .feminine, glosses: [])
        return LexiconReading(
            forms: [.init(number: .plural, grammaticalCase: .nominative)],
            senses: [.init(value: value, cues: [.init(languageCode: "en", text: "forms", number: .plural)])])
    }
}
