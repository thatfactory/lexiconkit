import CryptoKit
public import Foundation

/// A mapped, immutable reverse index of attested noun forms for one language.
public struct LexiconMorphology: Sendable {
    /// An independent native analysis. Multiple rows can describe one normalized surface.
    public struct Candidate: Equatable, Sendable {
        public let languageCode: String
        public let lemma: String
        public let numbers: [LexiconReading.Number]
        public let isRare: Bool
        public let isVariant: Bool
        public let sourceID: String
    }

    public let languageCode: String
    public let schemaVersion: Int
    public let sha256: String
    public let rowCount: Int
    private let data: Data
    private let offsets: [UInt32]
    private let sourceID: String

    /// Verifies an explicitly selected index against its manifest, declared language and internal digest.
    /// Pin the external digest independently and keep the mapped file immutable for this value's lifetime.
    public init(contentsOf url: URL, manifestURL: URL, languageCode: String) throws {
        do {
            guard url.isFileURL, manifestURL.isFileURL else {
                throw LexiconModelError.corruptArtifact("morphology-location")
            }
            let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let start = try Self.verify(data, manifest: manifest, language: languageCode)
            let offsets = try Self.validateRows(data, start: start, manifest: manifest)
            self.languageCode = languageCode
            self.schemaVersion = Int(manifest.schemaVersion)
            self.sha256 = manifest.sha256
            self.rowCount = manifest.rowCount
            self.data = data
            self.offsets = offsets
            self.sourceID = manifest.sourceIDs[0]
            LexiconLogging.emit(.morphologyOpened)
        } catch {
            LexiconLogging.emit(.morphologyFailed)
            throw error
        }
    }

    /// Returns every source analysis for the complete surface in stable index order.
    public func lookup(_ text: String) -> [Candidate] {
        let key = Array((Self.normalize(text) + "\t").utf8)
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var lower = 0
            var upper = rowCount
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                let row = bytes[Int(offsets[middle])..<(Int(offsets[middle + 1]) - 1)]
                if row.lexicographicallyPrecedes(key) {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            var matches: [Candidate] = []
            for index in lower..<rowCount {
                let row = bytes[Int(offsets[index])..<(Int(offsets[index + 1]) - 1)]
                guard row.starts(with: key), let fields = Row(row) else {
                    break
                }
                matches.append(
                    Candidate(
                        languageCode: languageCode, lemma: String(decoding: fields.lemma, as: UTF8.self),
                        numbers: fields.numbers,
                        isRare: fields.flags & 1 != 0, isVariant: fields.flags & 2 != 0,
                        sourceID: sourceID))
            }
            return matches
        }
    }

    // MARK: - Private

    /// Metadata duplicated in the checksummed header and external manifest.
    private struct Header: Decodable {
        let languageCode: String
        let partOfSpeech: String
        let rowCount: Int
        let sourceIDs: [String]
    }

    /// Required external metadata. Extra producer build statistics are ignored.
    private struct Manifest: Decodable {
        let schemaVersion: UInt32
        let languageCode: String
        let byteCount: Int
        let sha256: String
        let projectionSHA256: String
        let rowCount: Int
        let sourceIDs: [String]
    }

    /// Validates the bounded header and the full artifact before walking any rows.
    private static func verify(_ data: Data, manifest: Manifest, language: String) throws -> Int {
        guard data.count >= 48, UInt32(exactly: data.count) != nil, data.starts(with: "TFMORP01".utf8) else {
            throw LexiconModelError.corruptArtifact("morphology-header")
        }
        let version = LexiconModel.uint32(data, at: 8)
        guard version == 1 else {
            throw LexiconModelError.unsupportedFormat(version)
        }
        guard let start = Int(exactly: LexiconModel.uint32(data, at: 12)), start > 16, start < data.count - 32 else {
            throw LexiconModelError.corruptArtifact("morphology-bounds")
        }
        let header = try JSONDecoder().decode(Header.self, from: data[16..<start])
        guard header.languageCode == language, !language.isEmpty, header.partOfSpeech == "noun",
            header.sourceIDs.count == 1, !header.sourceIDs[0].isEmpty, header.rowCount > 0,
            header.rowCount == manifest.rowCount,
            header.sourceIDs == manifest.sourceIDs, version == manifest.schemaVersion,
            manifest.languageCode == language, manifest.byteCount == data.count
        else {
            throw LexiconModelError.corruptArtifact("morphology-metadata")
        }
        guard SHA256.hash(data: data.dropLast(32)).elementsEqual(data.suffix(32)),
            digest(data) == manifest.sha256, digest(data[start..<(data.count - 32)]) == manifest.projectionSHA256
        else {
            throw LexiconModelError.corruptArtifact("morphology-checksum")
        }
        return start
    }

    /// Compares the exact producer digest encoding.
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Retains only row boundaries after checking all fields, references and strict UTF-8 byte order.
    private static func validateRows(_ data: Data, start: Int, manifest: Manifest) throws -> [UInt32] {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let end = bytes.count - 32
            var offsets = [UInt32(start)]
            var cursor = start
            var previous: Slice<UnsafeRawBufferPointer>?
            var seenFlags: UInt8 = 0
            while cursor < end {
                guard let next = bytes[cursor..<end].firstIndex(of: 10) else {
                    throw LexiconModelError.corruptArtifact("morphology-terminator")
                }
                let row = bytes[cursor..<next]
                guard previous?.lexicographicallyPrecedes(row) != false,
                    let fields = Row(row), isNormalized(fields.surface), isNormalized(fields.lemma)
                else {
                    throw LexiconModelError.corruptArtifact("morphology-row")
                }
                if previous?.dropLast(6).elementsEqual(row.dropLast(6)) != true {
                    seenFlags = 0
                }
                let bit: UInt8 = 1 << fields.flags
                guard seenFlags & bit == 0 else {
                    throw LexiconModelError.corruptArtifact("morphology-row")
                }
                seenFlags |= bit
                cursor = next + 1
                offsets.append(UInt32(cursor))
                previous = row
            }
            guard offsets.count - 1 == manifest.rowCount else {
                throw LexiconModelError.corruptArtifact("morphology-count")
            }
            return offsets
        }
    }

    /// Matches the producer's case conversion and whitespace rules while preserving diacritics.
    private static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .precomposedStringWithCanonicalMapping
    }

    /// Avoids allocating strings for ordinary lowercase ASCII. Other text needs the full Unicode check.
    private static func isNormalized(_ bytes: Slice<UnsafeRawBufferPointer>) -> Bool {
        guard !bytes.isEmpty else {
            return false
        }
        var space = true
        for byte in bytes {
            if byte > 127 {
                guard let text = String(validating: bytes, as: UTF8.self) else {
                    return false
                }
                return normalize(text).utf8.elementsEqual(bytes)
            }
            if byte < 32 || (65...90).contains(byte) || (space && byte == 32) {
                return false
            }
            space = byte == 32
        }
        return !space
    }

    /// A borrowed noun-form row. Version one has exactly one source and six fixed trailing bytes.
    private struct Row {
        let surface: Slice<UnsafeRawBufferPointer>
        let lemma: Slice<UnsafeRawBufferPointer>
        let mask: UInt8
        let flags: UInt8

        var numbers: [LexiconReading.Number] {
            mask == 1 ? [.singular] : (mask == 2 ? [.plural] : [.singular, .plural])
        }

        /// Checks the two text columns followed by tab, number, tab, flags, tab and source zero.
        init?(_ bytes: Slice<UnsafeRawBufferPointer>) {
            guard bytes.count >= 9 else {
                return nil
            }
            let tail = bytes.endIndex - 6
            guard bytes[tail] == 9, bytes[tail + 2] == 9, bytes[tail + 4] == 9, bytes[tail + 5] == 48,
                (49...51).contains(bytes[tail + 1]), (48...51).contains(bytes[tail + 3]),
                let separator = bytes[..<tail].firstIndex(of: 9)
            else {
                return nil
            }
            self.surface = bytes[..<separator]
            self.lemma = bytes[(separator + 1)..<tail]
            self.mask = bytes[tail + 1] - 48
            self.flags = bytes[tail + 3] - 48
        }
    }
}
