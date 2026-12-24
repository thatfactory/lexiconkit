import Foundation
import Testing

@testable import LexiconKit

/// Checks format-v1 integrity independently of the policy for using the loaded records.
struct EquivalenceIndexTests {
    /// One positive and a two-sense collision round-trip without changing source text or exact filters.
    @Test func preservesRawEvidence() throws {
        let fixture = try EquivalentFixture()
        let plain = try LexiconModel(
            contentsOf: fixture.base.modelURL, manifestURL: fixture.base.manifestURL,
            readingsURL: fixture.companion)
        let model = try fixture.open()
        #expect(!plain.hasEquivalents)
        #expect(model.hasEquivalents)
        #expect(
            try EquivalentFixture.digest(fixture.encoded())
                == "f05924f827f24c304751e1623a59c3304954eff39d5119ba75e2aa70714ea9bb")
        #expect(try model.lookup("See") == plain.lookup("See"))
        #expect(try model.matchSense(for: "Haus", gloss: "casa", languageCodes: ["pt"]) == .notFound)
        let positive = try #require(
            model.readings(for: "Haus", gloss: "casa", languageCodes: ["pt"])?.first?.senses.first)
        #expect(positive.equivalents.map(\.expression) == ["casa"])
        #expect(!positive.matchesWholeGloss)
        let collisions = try #require(model.readings(for: "See")?.first?.senses).flatMap(\.equivalents)
        #expect(collisions.map(\.expression) == ["water", "water"])
        #expect(Set(collisions.map(\.canonicalReference)).count == 2)
    }

    /// The shared bad fixture is digest-valid but points outside the model.
    @Test func badDenseOffset() throws {
        var fixture = try EquivalentFixture()
        fixture.rows[2]["senseIndex"] = 4
        #expect(
            try EquivalentFixture.digest(fixture.encoded())
                == "7de20a2c33a930bb90698ce010c82373b8a73612b88637cc2c2bb6532605b31a")
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-offset")) { try fixture.open() }
    }

    /// The source lock and both model hashes must agree with the exact opened files.
    @Test(arguments: [
        "baseSHA256", "readingsSHA256", "sourceLockSHA256", "rulesSHA256", "normalizationVersion", "buildID",
    ])
    func wrongBinding(_ field: String) throws {
        var fixture = try EquivalentFixture()
        if field == "normalizationVersion" {
            fixture.manifest[field] = 4
        } else {
            fixture.manifest[field] = field == "rulesSHA256" ? "bad" : String(repeating: "f", count: 64)
        }
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-binding")) { try fixture.open() }
    }

    /// Rejects unsupported versions, omitted required companions, damaged bytes and malformed metadata.
    @Test func malformedFiles() throws {
        var fixture = try EquivalentFixture()
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-readings")) {
            try LexiconModel(
                contentsOf: fixture.base.modelURL, manifestURL: fixture.base.manifestURL,
                readingsURL: nil, equivalentsDirectory: fixture.directory)
        }
        #expect(throws: CocoaError.self) {
            try LexiconModel(
                contentsOf: fixture.base.modelURL, manifestURL: fixture.base.manifestURL,
                readingsURL: fixture.companion, equivalentsDirectory: fixture.directory)
        }
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-checksum")) { try fixture.open(truncate: true) }
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-json")) {
            try fixture.open(invalidEncoding: true)
        }
        fixture.manifest["languages"] = ["en", "pt-BR"]
        #expect(throws: LexiconModelError.corruptArtifact("equivalent-metadata")) { try fixture.open() }
        fixture.manifest["formatVersion"] = 2
        #expect(throws: LexiconModelError.unsupportedFormat(2)) { try fixture.open() }
    }

    /// Every supplied row must be normalized, supported, unique and anchored to the declared noun sense.
    @Test(arguments: [
        "duplicate", "order", "language", "lemma", "gloss", "reference", "head", "number", "proof", "duplicateProof",
        "scope", "qualifier", "expression",
    ])
    func inconsistentRecord(_ field: String) throws {
        var fixture = try EquivalentFixture()
        var reason = "equivalent-row"
        switch field {
        case "duplicate": fixture.rows.append(fixture.rows[2])
        case "order": fixture.rows.swapAt(1, 2)
        case "language": fixture.rows[1]["languageCode"] = "pt"
        case "lemma":
            fixture.rows[1]["lemma"] = "Haus"
            reason = "equivalent-anchor"
        case "gloss":
            fixture.rows[1]["englishGloss"] = "sea"
            reason = "equivalent-anchor"
        case "reference":
            fixture.rows[1]["canonicalReference"] = fixture.rows[0]["canonicalReference"]
            reason = "equivalent-reference"
        case "head":
            fixture.rows[2]["lexemeIndex"] = 0
            reason = "equivalent-offset"
        case "number": fixture.rows[0]["number"] = "plural"
        case "duplicateProof": fixture.rows[1]["proofIDs"] = fixture.rows[0]["proofIDs"]
        case "proof": fixture.rows[1]["proofIDs"] = ["missing"]
        case "scope": fixture.rows[1]["scope"] = "surface"
        case "qualifier": fixture.rows[1]["qualifiers"] = ["restricted"]
        default: fixture.rows[0]["expression"] = "CASA"
        }
        #expect(throws: LexiconModelError.corruptArtifact(reason)) { try fixture.open() }
    }
}
