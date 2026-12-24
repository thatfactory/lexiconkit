import CryptoKit
import Foundation
import GermanLexicon
import LexiconKit
import Testing

/// Reproduces the German v4 spelling census using public lookups for every qualifying key.
struct PluralCoverageTests {
    /// Pins both input files before using their private layout to enumerate the spelling index.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"] != nil))
    func nominativePluralCoverage() throws {
        // Given
        let directory = try #require(ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"])
        let root = URL(filePath: directory)
        let base = root.appending(path: "German.lexicon")
        let companion = root.appending(path: "German.readings")
        let data = try pinned(base, sha256: "153825e5dca6d5fd23e2079bba303cad31418dafd76d59398d06f86ed6825c92")
        let readings = try pinned(companion, sha256: "53c733e3bd0e46515d368f965d91da6ca589036526d710df67df85a52d108995")
        let model = try LexiconModel(
            contentsOf: base, manifestURL: root.appending(path: "manifest.json"), readingsURL: companion)

        // When
        let counts = try census(data, readings, model)

        // Then
        print(String(decoding: try JSONEncoder().encode(counts), as: UTF8.self))
        #expect(counts.spellings == 52_735)
        #expect(counts.resolved == 30_982)
        #expect(counts.competing == 17_896)
        #expect(counts.incomplete == 3_857)
        #expect(counts.withNumber == 48_878)
        #expect(counts.english == 52_726)
        #expect(counts.portuguese == 7_294)
        #expect(counts.rare == 152)
        #expect(counts.rareOnly == 147)
        #expect(counts.generic == 7_267)
        #expect(counts.brazilian == 79)
        #expect(counts.overlap == 52)
    }

    /// Compare the same spelling cohort with a chosen optional distribution, preserving all strict outcomes.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EQUIVALENTS_DIRECTORY"] != nil))
    func indexedCoverage() throws {
        let root = URL(filePath: try #require(ProcessInfo.processInfo.environment["GERMAN_V4_DIRECTORY"]))
        let directory = URL(filePath: try #require(ProcessInfo.processInfo.environment["EQUIVALENTS_DIRECTORY"]))
        let base = root.appending(path: "German.lexicon")
        let companion = root.appending(path: "German.readings")
        let data = try pinned(base, sha256: "153825e5dca6d5fd23e2079bba303cad31418dafd76d59398d06f86ed6825c92")
        let readings = try pinned(companion, sha256: "53c733e3bd0e46515d368f965d91da6ca589036526d710df67df85a52d108995")
        let additional = ProcessInfo.processInfo.environment["VERIFICATION_DIRECTORY"].map { URL(filePath: $0) }
        let model = try LexiconModel(
            contentsOf: base, manifestURL: root.appending(path: "manifest.json"), readingsURL: companion,
            equivalentsDirectory: directory, verificationDirectory: additional,
            verificationManifestSHA256: ProcessInfo.processInfo.environment["VERIFICATION_SHA256"])
        let counts = try census(data, readings, model)
        print("Indexed coverage", String(decoding: try JSONEncoder().encode(counts), as: UTF8.self))
        #expect(model.hasEquivalents)
        #expect(counts.spellings == 52_735)
        #expect(counts.english == 52_726)
        #expect(counts.portuguese == 7_294)
        #expect(counts.generic == 7_267)
        #expect(counts.brazilian == 79)
        #expect(counts.overlap == 52)
        #expect(counts.resolved == 30_982)
        #expect(counts.competing == 17_896)
        #expect(counts.incomplete == 3_857)
        #expect(counts.rare == 152)
        #expect(counts.rareOnly == 147)
        #expect(counts.withNumber == 48_878)
    }

    // MARK: - Private

    /// Stops before reading any offsets unless the exact published bytes are present.
    private func pinned(_ url: URL, sha256: String) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try #require(digest == sha256)
        return data
    }

    /// Reads the low 32 bits of offsets and counts in these sub-4 GiB fixtures.
    private func integer(_ data: Data, at offset: Int) -> Int {
        data.withUnsafeBytes { bytes in
            Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        }
    }

    /// Prefilters the paired ordinary and rare posting masks before resolving each distinct key once.
    private func census(_ data: Data, _ readings: Data, _ model: LexiconModel) throws -> Counts {
        let strings = integer(data, at: 72)
        let pool = integer(data, at: 88)
        let keys = integer(data, at: 152)
        let masks = integer(readings, at: 12)
        var counts = Counts()
        var lemmas = Set<String>()
        for index in 0..<integer(data, at: 48) {
            let key = keys + index * 12
            let first = integer(data, at: key + 4)
            let end = first + integer(data, at: key + 8)
            guard
                (first..<end).contains(where: { posting in
                    let offset = masks + 2 * posting
                    return (readings[offset] | readings[offset + 1]) & 0x10 != 0
                })
            else {
                continue
            }
            let record = strings + integer(data, at: key) * 8
            let start = pool + integer(data, at: record)
            let endByte = start + integer(data, at: record + 4)
            let spelling = String(decoding: data[start..<endByte], as: UTF8.self)
            let groups = try model.readings(for: spelling) ?? []
            for group in groups
            where group.forms.contains(where: { $0.number == .plural && $0.grammaticalCase == .nominative }) {
                lemmas.formUnion(group.senses.map(\.value.lemma))
            }
            counts.record(groups)
        }
        counts.distinctLemmas = lemmas.count
        return counts
    }

    /// Measures evidence on the qualifying heads and decisions across all competing heads.
    private struct Counts: Encodable {
        var overlap = 0
        var reviewedBrazilian = 0
        var newBrazilian = 0
        var newExplicit = 0
        var missingPortuguese = 0
        var distinctLemmas = 0
        var spellings = 0
        var resolved = 0
        var competing = 0
        var incomplete = 0
        var withNumber = 0
        var english = 0
        var portuguese = 0
        var brazilian = 0
        var generic = 0
        var rare = 0
        var rareOnly = 0
        var equivalentSpellings = 0
        var additionalEnglish = 0
        var additionalPortuguese = 0
        var additionalGeneric = 0
        var additionalBrazilian = 0

        /// Includes rare forms in both the population and each resolution pass.
        mutating func record(_ groups: [LexiconReading]) {
            let relevant = groups.filter { group in
                group.forms.contains { $0.number == .plural && $0.grammaticalCase == .nominative }
            }
            guard !relevant.isEmpty else {
                return
            }
            spellings += 1
            let plurals = relevant.flatMap(\.forms).filter { $0.number == .plural && $0.grammaticalCase == .nominative }
            rare += plurals.contains(where: \.isRare) ? 1 : 0
            rareOnly += plurals.allSatisfy(\.isRare) ? 1 : 0
            let languages = Set(relevant.flatMap(\.senses).flatMap(\.value.glosses).map(\.languageCode))
            english += languages.contains("en") ? 1 : 0
            portuguese += languages.isDisjoint(with: ["pt", "pt-BR"]) ? 0 : 1
            generic += languages.contains("pt") ? 1 : 0
            brazilian += languages.contains("pt-BR") ? 1 : 0
            let equivalents = Set(
                relevant.flatMap(\.senses).flatMap(\.equivalents).filter { $0.number == nil }.map(\.languageCode))
            let rows = relevant.flatMap(\.senses).flatMap(\.verification)
            let regions = Set(rows.map(\.region))
            overlap += languages.isSuperset(of: ["pt", "pt-BR"]) ? 1 : 0
            reviewedBrazilian += regions.contains("reviewedForBrazil") ? 1 : 0
            if !languages.union(equivalents).contains("pt-BR") {
                newBrazilian += regions.isDisjoint(with: ["reviewedForBrazil", "explicitBR"]) ? 0 : 1
                newExplicit += regions.contains("explicitBR") ? 1 : 0
            }
            missingPortuguese +=
                languages.union(equivalents).union(rows.map(\.languageCode)).isDisjoint(with: ["pt", "pt-BR"]) ? 1 : 0
            let additional = equivalents.subtracting(languages)
            equivalentSpellings += equivalents.isEmpty ? 0 : 1
            additionalEnglish += additional.contains("en") ? 1 : 0
            additionalPortuguese +=
                languages.isDisjoint(with: ["pt", "pt-BR"]) && !additional.isDisjoint(with: ["pt", "pt-BR"]) ? 1 : 0
            additionalGeneric += additional.contains("pt") ? 1 : 0
            additionalBrazilian += additional.contains("pt-BR") ? 1 : 0
            let plain = GermanArticle.resolve(groups, standaloneNominative: true)
            resolved += plain.article == "die" ? 1 : 0
            competing += plain.reason == .competingForms ? 1 : 0
            incomplete += plain.reason == .incompleteEvidence ? 1 : 0
            let oracle = GermanArticle.resolve(groups, numberHint: .plural, standaloneNominative: true)
            withNumber += oracle.article == "die" ? 1 : 0
        }
    }
}
