import CryptoKit
import Foundation

/// Validates the complete companion before exposing its posting-aligned bit sets.
struct ReadingIndex {
    /// Describes the exact base and the small sense-specific evidence table.
    private struct Header: Decodable {
        /// Identifies a reviewed cue by its dense base sense index.
        struct Cue: Decodable {
            let senseIndex: Int
            let languageCode: String
            let text: String
            let number: LexiconReading.Number
        }
        let baseSHA256: String
        let postingCount: Int
        let cues: [Cue]
    }

    let bytes: Data
    private let start: Int
    private let cues: [Int: [LexiconReading.Cue]]

    /// Rejects corrupt layouts and digest mismatches before the first query.
    init(url: URL, base: Data, digest: String, postings: Int, senses: Int) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count >= 48, data.prefix(8) == Data("TFREAD01".utf8) else {
            throw LexiconModelError.corruptArtifact("reading-header")
        }
        let version = LexiconModel.uint32(data, at: 8)
        guard version == 1 else { throw LexiconModelError.unsupportedFormat(version) }
        let offset = Int(LexiconModel.uint32(data, at: 12))
        let end = data.count - 32
        guard offset >= 16, offset <= end, (end - offset) % 2 == 0, (end - offset) / 2 == postings else {
            throw LexiconModelError.corruptArtifact("reading-bounds")
        }
        guard data.suffix(32).elementsEqual(SHA256.hash(data: data.prefix(end))),
            let header = try? JSONDecoder().decode(Header.self, from: data[16..<offset]),
            header.postingCount == postings, header.baseSHA256 == digest,
            SHA256.hash(data: base).map({ String(format: "%02x", $0) }).joined() == digest
        else { throw LexiconModelError.corruptArtifact("reading-integrity") }
        var entries: [Int: [LexiconReading.Cue]] = [:]
        for cue in header.cues {
            guard (0..<senses).contains(cue.senseIndex), !cue.languageCode.isEmpty, !cue.text.isEmpty,
                LexiconModel.normalizedGloss(cue.text) == cue.text,
                entries[cue.senseIndex]?.contains(where: { $0.languageCode == cue.languageCode && $0.text == cue.text })
                    != true
            else { throw LexiconModelError.corruptArtifact("reading-cue") }
            entries[cue.senseIndex, default: []].append(
                .init(languageCode: cue.languageCode, text: cue.text, number: cue.number))
        }
        bytes = data
        start = offset
        cues = entries
    }

    /// Decodes each mask independently to keep rare and ordinary forms distinct.
    func forms(at posting: Int) -> [LexiconReading.Form] {
        let offset = start + posting * 2
        let cases: [LexiconReading.Case] = [.nominative, .accusative, .dative, .genitive]
        var result: [LexiconReading.Form] = []
        for slot in 0..<2 {
            let mask = bytes[offset + slot]
            for bit in 0..<8 where mask & (1 << bit) != 0 {
                result.append(
                    .init(number: bit < 4 ? .singular : .plural, grammaticalCase: cases[bit % 4], isRare: slot == 1))
            }
        }
        return result
    }

    /// Restricts reviewed evidence to the exact sense and language selection.
    func matchingCues(at sense: Int, normalized: String?, languages: Set<String>) -> [(
        offset: Int, element: LexiconReading.Cue
    )] {
        (cues[sense] ?? []).enumerated().filter {
            languages.contains($0.element.languageCode) && $0.element.text == normalized
        }
    }
}
