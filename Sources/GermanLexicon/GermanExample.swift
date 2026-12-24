import Foundation

/// A request-local context. Byte bounds are zero-based, half-open UTF-8 offsets.
public struct GermanExample: Sendable {
    public enum ValidationError: Error, Sendable { case invalidContext, invalidSpan, oversized }

    public let german: String
    public let translation, languageCode: String?
    public let germanSpan, translationSpan: Range<Int>?
    let term: String
    let gloss: String?
    let unambiguous: Bool

    /// Validate both complete sentences and the actual targets before looking for reviewed cues.
    public init(
        term: String, gloss: String?, german: String, germanSpan: Range<Int>? = nil,
        translation: String? = nil, languageCode: String? = nil, translationSpan: Range<Int>? = nil
    ) throws {
        guard (translation == nil) == (languageCode == nil), translation != nil || translationSpan == nil,
            translation == nil || gloss != nil,
            languageCode.map({ ["en", "pt", "pt-BR"].contains($0) }) ?? (translation == nil)
        else { throw ValidationError.invalidContext }
        let primary = try Self.check(german, target: term, span: germanSpan)
        var secondary = true
        if let translation, let gloss { secondary = try Self.check(translation, target: gloss, span: translationSpan) }
        self.term = term
        self.gloss = gloss
        self.german = german
        self.translation = translation
        self.languageCode = languageCode
        self.germanSpan = germanSpan
        self.translationSpan = translationSpan
        unambiguous = primary && secondary
    }

    private static func check(_ text: String, target: String, span: Range<Int>?) throws -> Bool {
        guard text.utf8.count <= 2048 else { throw ValidationError.oversized }
        guard !target.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ValidationError.invalidContext
        }
        func boundary(_ range: Range<String.Index>) -> Bool {
            let before = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
            let after = range.upperBound == text.endIndex || !text[range.upperBound].isLetter
            return before && after
        }
        if let span {
            guard span.lowerBound >= 0, span.upperBound <= text.utf8.count, !span.isEmpty,
                let start = String.Index(
                    text.utf8.index(text.utf8.startIndex, offsetBy: span.lowerBound), within: text),
                let end = String.Index(text.utf8.index(text.utf8.startIndex, offsetBy: span.upperBound), within: text),
                boundary(start..<end), text[start..<end].lowercased() == target.lowercased()
            else { throw ValidationError.invalidSpan }
            return true
        }
        var count = 0
        var position = text.startIndex
        while position < text.endIndex,
            let range = text.range(of: target, options: .caseInsensitive, range: position..<text.endIndex)
        {
            if boundary(range) { count += 1 }
            position = range.upperBound
        }
        return count == 1
    }
}
