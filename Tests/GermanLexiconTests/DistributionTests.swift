import CryptoKit
import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Behavioral contract shared with producer candidates. No snapshot offsets, proof IDs or census totals.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LEXICON_INSTALLATION"] != nil), .serialized)
struct DistributionTests {
    private let root: URL
    private let pin: String

    init() throws {
        root = URL(filePath: try #require(ProcessInfo.processInfo.environment["LEXICON_INSTALLATION"]))
        pin = try #require(ProcessInfo.processInfo.environment["VERIFICATION_SHA256"])
    }

    @Test func optionalPacks() throws {
        // Given
        let bare = try open(readings: false)
        let strict = try bare.lookup("Häuser")
        // When
        for equivalents in [false, true] {
            for verification in [false, true] {
                let model = try open(equivalents: equivalents, verification: verification)
                // Then
                #expect(model.hasEquivalents == equivalents)
                #expect(model.hasVerification == verification)
                #expect(try model.lookup("Häuser") == strict)
                #expect(try model.lookup("nonexistent-fixture-128") == .notFound)
            }
        }
        #expect(strict != .notFound)
        #expect(try bare.readings(for: "Häuser") == nil)
    }

    @Test func regionalAndGrammaticalEvidence() throws {
        // Given
        let model = try open(equivalents: true, verification: true)
        let packs = try ["en", "pt"].map { try morphology($0, language: $0) }
        let readings = try #require(try model.readings(for: "Häuser", gloss: "casas", languageCodes: ["pt", "pt-BR"]))
        #expect(
            readings.flatMap(\.senses).contains { $0.value.lemma == "Haus" && $0.value.grammaticalGender == .neuter })
        #expect(packs[0].lookup("children").contains { $0.lemma == "child" })
        #expect(packs[1].lookup("cães").contains { $0.lemma == "cão" })
        // When
        for selected in [[], [packs[0]], [packs[1]], packs] {
            func answer(_ policy: GermanVerification.Policy, fallback: Bool = false) -> GermanVerification {
                GermanVerification.resolve(
                    readings: readings, gloss: "casas", languageCodes: ["pt-BR"],
                    fallbackToPortuguese: fallback, regionalPolicy: policy, standaloneNominative: true,
                    morphology: selected)
            }
            // Then
            let reviewed = answer(.brazilianUsage)
            #expect(reviewed.translation == .supported && reviewed.regional == .reviewedForBrazil)
            #expect(reviewed.grammar.number == .plural)
            #expect(reviewed.grammar.grammaticalCase == .nominative)
            #expect(reviewed.grammar.article == "die")
            #expect(reviewed.combined && reviewed.uniqueReference == nil)
            #expect(answer(.upstreamOnly).translation == .unverified)
            let generic = answer(.upstreamOnly, fallback: true)
            #expect(generic.combined == selected.contains { $0.languageCode == "pt" })
            if generic.combined { #expect(generic.regional == .genericFallback) }
        }
        let missing = GermanVerification.resolve(readings: readings, gloss: "unattested-fixture", languageCodes: ["en"])
        #expect(missing.translation == .unverified && !missing.combined)
    }

    @Test func invalidInstallations() throws {
        // Given
        let scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try FileManager.default.copyItem(at: root.appending(path: "Verification"), to: scratch)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scratch.path)
        let manifest = scratch.appending(path: "manifest.json")
        let bytes = try Data(contentsOf: manifest)
        // When a pack is supplied incompletely, swapped or internally inconsistent
        #expect(throws: (any Error).self) { _ = try morphology("en", language: "pt") }
        #expect(throws: (any Error).self) { _ = try morphology("pt", language: "en") }
        #expect(throws: (any Error).self) {
            _ = try open(verification: true, digest: String(repeating: "0", count: 64))
        }
        #expect(throws: (any Error).self) { _ = try open(readings: false, verification: true) }
        #expect(throws: (any Error).self) { _ = try open(readings: false, equivalents: true) }
        #expect(throws: (any Error).self) { _ = try open(companion: manifest) }
        // Then even a matching external digest cannot legitimize unsupported or stale bindings
        for field in ["formatVersion", "sourceLockSHA256", "baseSHA256", "readingsSHA256"] {
            var object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            if field == "formatVersion" {
                object[field] = 999
            } else {
                object[field] = String(repeating: "0", count: 64)
            }
            let changed = try JSONSerialization.data(withJSONObject: object)
            try changed.write(to: manifest, options: .atomic)
            let digest = SHA256.hash(data: changed).map { String(format: "%02x", $0) }.joined()
            #expect(throws: (any Error).self) { _ = try open(verification: true, pack: scratch, digest: digest) }
        }
        try bytes.write(to: manifest, options: .atomic)
        for file in ["proofs.json", "competitors.json", "cues.json", "index.json"] {
            let item = scratch.appending(path: file)
            try FileManager.default.removeItem(at: item)
            #expect(throws: (any Error).self) { _ = try open(verification: true, pack: scratch) }
            try Data("[]".utf8).write(to: item)
            #expect(throws: (any Error).self) { _ = try open(verification: true, pack: scratch) }
            try Data(contentsOf: root.appending(path: "Verification/\(file)")).write(to: item)
        }
        _ = try open(verification: true, pack: scratch)
    }

    // MARK: - Private

    private func morphology(_ file: String, language: String) throws -> LexiconMorphology {
        try LexiconMorphology(
            contentsOf: root.appending(path: "Morphology/\(file).morphology"),
            manifestURL: root.appending(path: "Morphology/\(file).json"), languageCode: language)
    }

    private func open(
        readings: Bool = true, equivalents: Bool = false, verification: Bool = false,
        companion: URL? = nil, pack: URL? = nil, digest: String? = nil
    ) throws -> LexiconModel {
        try LexiconModel(
            contentsOf: root.appending(path: "German/German.lexicon"),
            manifestURL: root.appending(path: "German/manifest.json"),
            readingsURL: readings ? companion ?? root.appending(path: "German/German.readings") : nil,
            equivalentsDirectory: equivalents ? root.appending(path: "Equivalents") : nil,
            verificationDirectory: verification ? pack ?? root.appending(path: "Verification") : nil,
            verificationManifestSHA256: verification ? digest ?? pin : nil)
    }
}
