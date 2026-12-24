import LexiconKit

extension GermanVerification {
    /// Number evidence for an exact dictionary phrase. The head supplies no translation of its own.
    public struct PhraseHead: Encodable, Equatable, Sendable {
        public let languageCode, lemma, sourceID, rule: String
        /// Zero-based word position in the original lowercase phrase.
        public let tokenIndex: Int

        /// Accept only simple nominal structures with native support for both nouns.
        static func singular(
            _ expression: String, language: String, morphology: [LexiconMorphology]
        ) -> Self? {
            guard expression.contains(" "), expression == expression.lowercased() else { return nil }
            let words = expression.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
            guard words.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) }) else { return nil }
            let position: Int
            let rule: String
            if words.count == 3,
                (language == "en" && words[1] == "of")
                    || (language == "pt" && ["de", "da", "do"].contains(words[1]))
            {
                position = 0
                rule = "nominalComplement"
            } else if language == "en", words.count == 2 {
                position = 1
                rule = "nounCompound"
            } else {
                return nil
            }

            let head = words[position]
            let other = words[position == 0 ? 2 : 0]
            guard !excluded.contains(head), !excluded.contains(other) else { return nil }
            let packs = morphology.filter { $0.languageCode == language }
            guard !packs.isEmpty, packs.allSatisfy({ $0.lookup(expression).isEmpty }) else { return nil }
            let analyses = packs.flatMap { $0.lookup(head) }
            guard let source = analyses.first?.sourceID,
                analyses.allSatisfy({
                    $0.sourceID == source && $0.lemma == head && $0.numbers == [.singular] && !$0.isVariant
                        && !$0.isRare
                })
            else { return nil }
            let dependents = packs.flatMap { $0.lookup(other) }
            guard !dependents.isEmpty,
                dependents.allSatisfy({
                    $0.sourceID == source && !$0.isVariant && !$0.isRare
                        && (position == 0 || ($0.lemma == other && $0.numbers == [.singular]))
                })
            else { return nil }
            return Self(languageCode: language, lemma: head, sourceID: source, rule: rule, tokenIndex: position)
        }

        /// Function words and metalinguistic glosses can also have native noun entries.
        private static let excluded: Set<String> = [
            "a", "an", "the", "as", "and", "but", "or", "not", "no", "of", "on", "in", "at", "by", "out", "up",
            "to", "from", "for", "it", "with", "without", "who", "one", "someone", "something", "form", "noun",
            "plural", "singular", "verb", "adjective", "alternative", "spelling", "abbreviation", "synonym",
            "de", "da", "do", "o", "os", "um", "uma", "e", "ou", "em", "não", "forma", "substantivo",
        ]
    }
}
