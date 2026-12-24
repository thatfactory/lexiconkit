import Foundation
import Testing

@testable import LexiconKit

struct LexiconModelTests {
    /// Checks both successful modes and the common failure boundary.
    @Test func modelEventsExposeOnlyFixedLifecycleOutcomes() {
        #expect(LexiconLogging.Event.verificationFailed.message == "📖 Verification pack open failed")
        #expect(LexiconLogging.Event.verificationOpened.message == "📖 Verification pack opened")
        #expect(LexiconLogging.Event.equivalentsFailed.message == "📖 Lexicon model open with equivalents failed")
        #expect(LexiconLogging.Event.openedWithEquivalents.message == "📖 Lexicon model opened with equivalents")
        #expect(LexiconLogging.Event.failed.message == "📖 Lexicon model open failed")
        #expect(LexiconLogging.Event.morphologyFailed.message == "📖 Morphology index open failed")
        #expect(LexiconLogging.Event.morphologyOpened.message == "📖 Morphology index opened")
        #expect(LexiconLogging.Event.opened.message == "📖 Lexicon model opened")
        #expect(LexiconLogging.Event.openedWithReadings.message == "📖 Lexicon model opened with readings")
    }

    @Test func exactLemmaAndFormLookupReturnTheSameSense() throws {
        let fixture = try ModelFixture()
        let model = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)

        let lemma = try #require(model.lookup("Haus").uniqueSense)
        let form = try #require(model.lookup("Häuser").uniqueSense)

        #expect(lemma == form)
        #expect(lemma.lemma == "Haus")
        #expect(lemma.grammaticalGender == .neuter)
    }

    @Test func exactGlossNarrowsAnAmbiguousHomograph() throws {
        let fixture = try ModelFixture()
        let model = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)

        let unresolved = try model.lookup("See")
        let lake = try model.matchSense(for: "See", gloss: " LAKE ", languageCodes: ["en"])

        #expect(unresolved.multipleSenses?.count == 2)
        #expect(lake.uniqueSense?.grammaticalGender == .masculine)
    }

    @Test func nonNounAndUnknownTermsRemainExplicit() throws {
        let fixture = try ModelFixture()
        let model = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)

        #expect(try model.lookup("laufen").uniqueSense?.partOfSpeech == .other("verb"))
        #expect(try model.lookup("unbekannt") == .notFound)
    }

    @Test func fullVerificationRejectsChangedBytes() throws {
        let fixture = try ModelFixture()
        var bytes = try Data(contentsOf: fixture.modelURL)
        bytes.append(0)
        try bytes.write(to: fixture.modelURL)

        #expect(throws: LexiconModelError.corruptArtifact("artifact-byte-count")) {
            try LexiconModel.verifyArtifact(at: fixture.modelURL, against: fixture.manifestURL)
        }
    }

    @Test func lookupRejectsMalformedReachedPosting() throws {
        let fixture = try ModelFixture()
        var bytes = try Data(contentsOf: fixture.modelURL)
        let postingSection = Int(Self.uint64(bytes, at: 168))
        bytes.replaceSubrange(postingSection..<(postingSection + 4), with: Data(repeating: 0xFF, count: 4))
        try bytes.write(to: fixture.modelURL)
        try fixture.updateManifestChecksum()
        let model = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)

        #expect(throws: LexiconModelError.corruptArtifact("posting")) {
            try model.lookup("Haus")
        }
    }

    @Test func initializerRejectsUnsupportedFormat() throws {
        let fixture = try ModelFixture()
        var bytes = try Data(contentsOf: fixture.modelURL)
        bytes.replaceSubrange(8..<12, with: Data([2, 0, 0, 0]))
        try bytes.write(to: fixture.modelURL)
        try fixture.updateManifestChecksum()

        #expect(throws: LexiconModelError.unsupportedFormat(2)) {
            try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)
        }
    }

    @Test func initializerRejectsTruncatedArtifact() throws {
        let fixture = try ModelFixture()
        var bytes = try Data(contentsOf: fixture.modelURL)
        bytes.removeLast(1)
        try bytes.write(to: fixture.modelURL)
        try fixture.updateManifestChecksum()

        #expect(throws: LexiconModelError.corruptArtifact("section-bounds")) {
            try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)
        }
    }

    /// Exercises optional evidence without changing base lookup semantics.
    @Test func optionalCompanionDistinguishesAbsenceFromAnEmptyLookup() throws {
        let fixture = try ModelFixture()
        let bare = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL)
        #expect(try bare.readings(for: "Haus") == nil)
        let url = try fixture.companion()
        let model = try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL, readingsURL: url)
        #expect(try model.readings(for: "unknown") == [])
        #expect(try model.lookup("See") == bare.lookup("See"))
        #expect(try model.matchSense(for: "See", gloss: "lakes", languageCodes: ["en"]) == .notFound)
        let readings = try #require(model.readings(for: " See ", gloss: " LAKES ", languageCodes: ["en"])?.first)
        #expect(readings.senses.count == 2)
        #expect(readings.senses[0].cues.first?.number == .plural)
        #expect(readings.senses[1].cues.isEmpty)
        #expect(!readings.senses[0].matchesWholeGloss)
        #expect(try model.readings(for: "See", gloss: "lakes", languageCodes: ["pt"])?.first?.senses[0].cues == [])
        #expect(
            try model.readings(for: "See", gloss: "lake", languageCodes: ["en"])?.first?.senses[0].matchesWholeGloss
                == true)
        let forms = try #require(model.readings(for: " Ha\u{308}user ")?.first?.forms)
        #expect(
            forms == [
                .init(number: .plural, grammaticalCase: .nominative),
                .init(number: .plural, grammaticalCase: .dative, isRare: true),
            ])
        #expect(try model.readings(for: "laufen")?.first?.forms.isEmpty == true)
        try FileManager.default.removeItem(at: url)
        #expect(throws: (any Error).self) {
            try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL, readingsURL: url)
        }
    }

    /// Exercises corrupt offsets, versions, checksums and cue bounds.
    @Test(arguments: [8, 12, 16, -1, -2, -3])
    func malformedCompanionsFailClosed(damage: Int) throws {
        let fixture = try ModelFixture()
        let url = try fixture.companion(sense: damage == -2 ? 99 : 1)
        if damage >= 0 {
            var bytes = try Data(contentsOf: url)
            bytes[damage] = 255
            try bytes.write(to: url)
        } else if damage == -1 {
            var bytes = try Data(contentsOf: fixture.modelURL)
            bytes[200] ^= 1
            try bytes.write(to: fixture.modelURL)
        } else if damage == -3 {
            try Data().write(to: url)
        }
        let expected: LexiconModelError
        switch damage {
        case 8: expected = .unsupportedFormat(255)
        case 12: expected = .corruptArtifact("reading-bounds")
        case -2: expected = .corruptArtifact("reading-cue")
        case -3: expected = .corruptArtifact("reading-header")
        default: expected = .corruptArtifact("reading-integrity")
        }
        #expect(throws: expected) {
            try LexiconModel(contentsOf: fixture.modelURL, manifestURL: fixture.manifestURL, readingsURL: url)
        }
    }

    private static func uint64(_ data: Data, at offset: Int) -> UInt64 {
        (0..<8).reduce(0) { $0 | UInt64(data[offset + $1]) << UInt64($1 * 8) }
    }
}

extension LexiconModelLookupResult {
    fileprivate var multipleSenses: [LexiconModelSense]? {
        guard case .multiple(let senses) = self else { return nil }
        return senses
    }

    fileprivate var uniqueSense: LexiconModelSense? {
        guard case .unique(let sense) = self else { return nil }
        return sense
    }
}
