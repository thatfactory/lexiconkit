import LexiconKit

/// Annotates all original senses while keeping whole-gloss, reviewed and inflection evidence independent.
struct GlossEvidence {
    let readings: [LexiconReading]
    let languages: Set<String>
    let indices: [Int]
    let nativeCandidates: [LexiconMorphology.Candidate]
    let nativeNumber: LexiconReading.Number?
    let alignment: GermanInterpretation.Alignment
    private let cueNumbers: Set<LexiconReading.Number>

    var strength: GermanInterpretation.Strength {
        switch alignment {
        case .ambiguous: .conditional
        case .notRequested, .unverified: nativeNumber == nil ? .grammarOnly : .conditional
        case .inflectedLemma, .reviewedTranslation, .wholeGloss: .verified
        }
    }

    /// A fallback can replace only an explicitly requested regional language with no regional evidence.
    init(
        readings: [LexiconReading], gloss: String?, languages: Set<String>, fallback: Bool,
        morphology: [LexiconMorphology]
    ) {
        let normalized = gloss.map(LexiconModel.normalizedGloss)
        let candidates =
            gloss.map { text in
                morphology.filter {
                    languages.contains($0.languageCode)
                        || (fallback && languages.contains("pt-BR") && $0.languageCode == "pt")
                }.flatMap { $0.lookup(text) }
            } ?? []
        let effective = Self.effectiveLanguages(
            languages, normalized: normalized, fallback: fallback, senses: readings.flatMap(\.senses),
            candidates: candidates)
        self.languages = effective
        self.readings = Self.annotate(readings, normalized: normalized, languages: effective)
        let native = candidates.filter { effective.contains($0.languageCode) }
        nativeCandidates = native
        let senses = self.readings.flatMap(\.senses)
        let links = Self.lemmaLinks(native, morphology: morphology)
        indices = senses.indices.filter { index in
            let sense = senses[index]
            return sense.matchesWholeGloss || !sense.cues.isEmpty
                || (sense.value.partOfSpeech == .noun
                    && sense.value.glosses.contains {
                        links.contains(
                            .init(languageCode: $0.languageCode, text: LexiconModel.normalizedGloss($0.text)))
                    })
        }
        nativeNumber = Self.consensus(
            native, matched: indices.map { senses[$0] }, normalized: normalized, languages: effective, links: links)
        cueNumbers = Set(senses.flatMap(\.cues).map(\.number))
        if indices.count > 1 {
            alignment = .ambiguous
        } else if !cueNumbers.isEmpty {
            alignment = .reviewedTranslation
        } else if let index = indices.first {
            alignment = senses[index].matchesWholeGloss ? .wholeGloss : .inflectedLemma
        } else {
            alignment = gloss == nil ? .notRequested : .unverified
        }
    }

    /// Rejects inconsistent strong constraints before considering individual readings.
    func conflicts(with hint: LexiconReading.Number?) -> Bool {
        cueNumbers.union([hint, nativeNumber].compactMap { $0 }).count > 1
    }

    // MARK: - Private

    /// Once a sense is linked, unrelated languages or homographs cannot supply its number.
    private static func consensus(
        _ native: [LexiconMorphology.Candidate], matched: [LexiconReading.Sense], normalized: String?,
        languages: Set<String>, links: Set<LexiconModelGloss>
    ) -> LexiconReading.Number? {
        let reviewed = Set(matched.flatMap(\.cues).map(\.languageCode))
        var exact: Set<String> = []
        var inflected: Set<LexiconModelGloss> = []
        for sense in matched {
            for gloss in sense.value.glosses where languages.contains(gloss.languageCode) {
                let key = LexiconModelGloss(
                    languageCode: gloss.languageCode, text: LexiconModel.normalizedGloss(gloss.text))
                if key.text == normalized {
                    exact.insert(key.languageCode)
                }
                if sense.value.partOfSpeech == .noun, links.contains(key) {
                    inflected.insert(key)
                }
            }
        }
        // An exact gloss may itself be a head with missing number evidence, such as “news”.
        // A plural of a different lemma cannot stand in for that head.
        let heads = native.filter { LexiconModel.normalizedGloss($0.lemma) == normalized }
        guard exact.isSubset(of: Set(heads.map(\.languageCode))) else {
            return nil
        }
        let direct = exact.union(reviewed)
        let applicable = native.filter { candidate in
            matched.isEmpty || direct.contains(candidate.languageCode)
                || (candidate.numbers.contains(.plural)
                    && inflected.contains(
                        .init(languageCode: candidate.languageCode, text: LexiconModel.normalizedGloss(candidate.lemma))
                    ))
        }
        let numbers = Set(applicable.flatMap(\.numbers))
        return numbers.count == 1 ? numbers.first : nil
    }

    /// Admits only complete language-tagged noun glosses whose native lemma is attested as singular.
    private static func lemmaLinks(
        _ candidates: [LexiconMorphology.Candidate], morphology: [LexiconMorphology]
    ) -> Set<LexiconModelGloss> {
        var links: Set<LexiconModelGloss> = []
        for candidate in candidates where candidate.numbers.contains(.plural) {
            let supported = morphology.contains { index in
                index.languageCode == candidate.languageCode
                    && index.lookup(candidate.lemma).contains {
                        $0.lemma == candidate.lemma && $0.numbers.contains(.singular)
                    }
            }
            if supported {
                links.insert(
                    .init(languageCode: candidate.languageCode, text: LexiconModel.normalizedGloss(candidate.lemma)))
            }
        }
        return links
    }

    /// Limits the fallback to one missing regional language, independently of other requested languages.
    private static func effectiveLanguages(
        _ languages: Set<String>, normalized: String?, fallback: Bool, senses: [LexiconReading.Sense],
        candidates: [LexiconMorphology.Candidate]
    ) -> Set<String> {
        guard let normalized, fallback, languages.contains("pt-BR"), !languages.contains("pt") else {
            return languages
        }

        /// Checks each language independently. The user's interface locale has no role.
        func hasEvidence(_ language: String) -> Bool {
            candidates.contains { $0.languageCode == language }
                || senses.contains { sense in
                    sense.cues.contains {
                        $0.languageCode == language && LexiconModel.normalizedGloss($0.text) == normalized
                    }
                        || sense.value.glosses.contains {
                            $0.languageCode == language && LexiconModel.normalizedGloss($0.text) == normalized
                        }
                }
        }
        guard !hasEvidence("pt-BR"), hasEvidence("pt") else {
            return languages
        }
        return languages.subtracting(["pt-BR"]).union(["pt"])
    }

    /// Rebuilds the exact annotations for the effective filter without relabeling inferred links as exact.
    private static func annotate(
        _ readings: [LexiconReading], normalized: String?, languages: Set<String>
    ) -> [LexiconReading] {
        readings.map { reading in
            let senses = reading.senses.map { sense in
                LexiconReading.Sense(
                    value: sense.value,
                    matchesWholeGloss: sense.value.glosses.contains {
                        languages.contains($0.languageCode) && LexiconModel.normalizedGloss($0.text) == normalized
                    },
                    cues: sense.cues.filter {
                        languages.contains($0.languageCode) && LexiconModel.normalizedGloss($0.text) == normalized
                    })
            }
            return LexiconReading(forms: reading.forms, senses: senses)
        }
    }
}
