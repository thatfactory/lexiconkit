import Foundation
import Testing

@testable import LexiconKit

/// Exercise format 2 with small, checksum-valid fixtures independent of release resources.
struct VerificationIndexTests {
    @Test func validatesScopeAndProvenance() throws {
        // Given
        let fixture = try EquivalentFixture()
        let digest = String(repeating: "d", count: 64)
        var row = fixture.rows[0]
        row["languageCode"] = "pt-BR"
        row["region"] = "reviewedForBrazil"
        row["relation"] = "translation"
        row["domain"] = "residential"
        row["register"] = "standard"
        row["plural"] = "casas"
        row["rivals"] = [String]()
        row["proofIDs"] = [digest]
        let proof = ["id": digest, "recordSHA256": digest, "sourceID": "review", "field": "sample"]
        var manifest = fixture.manifest
        manifest["formatVersion"] = 2
        manifest["buildID"] = "verification-v2"
        for key in ["nativeLockSHA256", "ledgerSHA256", "reviewMetadataSHA256"] { manifest[key] = digest }
        var rival: EquivalentFixture.Object = [
            "lemma": "Haus", "lexemeIndex": 0, "sourceID": "dewiktionary-fixture", "recordSHA256": digest,
            "gender": "masculine", "formIndex": 0,
        ]
        func open(_ changed: EquivalentFixture.Object = [:], omit: String? = nil, damagedGroup: Bool = false) throws
            -> LexiconModel
        {
            var files: EquivalentFixture.Object = [:]
            let record = row.merging(changed) { _, new in new }
            for (file, items) in [
                ("index.json", [record]), ("proofs.json", [proof]), ("cues.json", []), ("competitors.json", [rival]),
            ] {
                var bytes = try JSONSerialization.data(withJSONObject: items, options: .sortedKeys)
                if damagedGroup && file == "index.json" {
                    bytes.removeLast()
                    bytes.append(contentsOf: ",\n]".utf8)
                }
                files[file] = [
                    "count": items.count, "byteCount": bytes.count, "sha256": EquivalentFixture.digest(bytes),
                ]
                let path = fixture.directory.appending(path: file)
                if file == omit { try FileManager.default.removeItem(at: path) } else { try bytes.write(to: path) }
            }
            manifest["files"] = files
            let bytes = try JSONSerialization.data(withJSONObject: manifest, options: .sortedKeys)
            try bytes.write(to: fixture.directory.appending(path: "manifest.json"))
            return try LexiconModel(
                contentsOf: fixture.base.modelURL, manifestURL: fixture.base.manifestURL,
                readingsURL: fixture.companion, equivalentsDirectory: nil, verificationDirectory: fixture.directory,
                verificationManifestSHA256: EquivalentFixture.digest(bytes))
        }
        // When
        let model = try open()
        let value = try #require(
            model.readings(for: "Haus", gloss: "casas", languageCodes: ["pt-BR"])?.first?.senses.first)
        // Then
        #expect(model.hasVerification && !model.hasEquivalents)
        #expect(!value.matchesWholeGloss && value.verification.count == 1)
        #expect(throws: LexiconModelError.corruptArtifact("verification-proof")) { try open(["proofIDs": ["missing"]]) }
        #expect(throws: LexiconModelError.corruptArtifact("verification-restriction")) {
            try open(["numberRestriction": "singular"])
        }
        #expect(throws: LexiconModelError.corruptArtifact("verification-scope")) { try open(["region": "generic"]) }
        #expect(throws: LexiconModelError.corruptArtifact("verification-anchor")) { try open(["lemma": "See"]) }
        #expect(throws: LexiconModelError.corruptArtifact("verification-offset")) { try open(["senseIndex": Int.max]) }
        #expect(throws: LexiconModelError.corruptArtifact("verification-resource")) { try open(omit: "proofs.json") }
        #expect(throws: LexiconModelError.corruptArtifact("verification-file")) { try open(damagedGroup: true) }
        #expect(value.competitors.count == 1)
        #expect(throws: LexiconModelError.corruptArtifact("verification-resource")) {
            try open(omit: "competitors.json")
        }
        rival["sourceID"] = "wikidata-lexemes-pt-fixture"
        #expect(throws: LexiconModelError.corruptArtifact("verification-competitor")) { try open() }
        rival["sourceID"] = "wikidata-lexemes-de-fixture"
        let alternative = try open().readings(for: "Haus")?.first?.senses.first?.competitors.first
        #expect(alternative?.sourceID == "wikidata-lexemes-de-fixture")
        rival["gender"] = "neuter"
        #expect(throws: LexiconModelError.corruptArtifact("verification-competitor")) { try open() }
        rival["gender"] = "masculine"
        rival["lexemeIndex"] = Int.max
        #expect(throws: LexiconModelError.corruptArtifact("verification-competitor")) { try open() }
        manifest["baseSHA256"] = digest
        #expect(throws: LexiconModelError.corruptArtifact("verification-binding")) { try open() }
    }
}
