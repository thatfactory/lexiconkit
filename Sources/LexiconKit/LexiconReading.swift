import Foundation

/// One exact posting. Forms describe the lexeme, while gloss evidence belongs to a single sense.
public struct LexiconReading: Equatable, Sendable {
    /// A number explicitly supported by this format.
    public enum Number: String, Codable, Sendable {
        case plural
        case singular
    }

    /// The cases encoded by version one of the reading companion.
    public enum Case: String, Codable, Sendable {
        case accusative
        case dative
        case genitive
        case nominative
    }

    /// An attested number and case pair. Rarity is a source qualification.
    public struct Form: Hashable, Sendable {
        public let number: Number
        public let grammaticalCase: Case
        public let isRare: Bool

        /// Creates a source form without assigning a sense or article.
        public init(number: Number, grammaticalCase: Case, isRare: Bool = false) {
            self.number = number
            self.grammaticalCase = grammaticalCase
            self.isRare = isRare
        }
    }

    /// A reviewed translation matching the supplied filter. It provides no case evidence.
    public struct Cue: Hashable, Sendable {
        public let languageCode: String
        public let text: String
        public let number: Number

        /// Creates a sense-specific number cue.
        public init(languageCode: String, text: String, number: Number) {
            self.languageCode = languageCode
            self.text = text
            self.number = number
        }
    }

    /// Only verified row projections cross the module boundary to a language-specific resolver.
    package struct Equivalent: Equatable, Sendable {
        package let canonicalReference: String
        package let languageCode: String
        package let expression: String
        package let kind: String
        package let proofIDs: [String]
        package let number: Number?
    }

    /// Keeps the original sense, whole-gloss match and cues separate from optional equivalent rows.
    public struct Sense: Equatable, Sendable {
        public let value: LexiconModelSense
        public let matchesWholeGloss: Bool
        public let cues: [Cue]

        package let cueOffsets: [Int]
        package let reference: String?
        package let verification: [VerificationIndex.Row]
        package let contextCues: [VerificationIndex.Cue]
        package let equivalents: [Equivalent]

        /// Resource metadata is separate from the public reading value.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.value == rhs.value && lhs.matchesWholeGloss == rhs.matchesWholeGloss && lhs.cues == rhs.cues
                && lhs.equivalents == rhs.equivalents
        }

        /// Associates filter results with their originating sense.
        public init(value: LexiconModelSense, matchesWholeGloss: Bool = false, cues: [Cue] = []) {
            self.init(value: value, matchesWholeGloss: matchesWholeGloss, cues: cues, equivalents: [])
        }

        /// Preserves optional rows for downstream adjudication without treating them as whole glosses.
        package init(
            value: LexiconModelSense, matchesWholeGloss: Bool, cues: [Cue], equivalents: [Equivalent],
            reference: String? = nil, cueOffsets: [Int]? = nil,
            verification: [VerificationIndex.Row] = [], contextCues: [VerificationIndex.Cue] = []
        ) {
            self.cueOffsets = cueOffsets ?? Array(cues.indices)
            self.reference = reference
            self.verification = verification
            self.contextCues = contextCues
            self.equivalents = equivalents
            self.value = value
            self.matchesWholeGloss = matchesWholeGloss
            self.cues = cues
        }
    }

    /// Explicit source forms for this posting. An empty list supplies no number or case.
    public let forms: [Form]
    /// All original senses in model order.
    public let senses: [Sense]

    /// Groups a lexeme's evidence without spreading its forms across homographs.
    public init(forms: [Form], senses: [Sense]) {
        self.forms = forms
        self.senses = senses
    }
}
