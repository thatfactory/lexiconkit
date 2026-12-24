import LexiconKit

/// Annotates all original senses while keeping whole-gloss, reviewed and inflection evidence independent.
struct GlossEvidence {
    let readings: [LexiconReading]
    let languages: Set<String>
    let indices: [Int]
    let nativeCandidates: [LexiconMorphology.Candidate]
    let nativeNumber: LexiconReading.Number?
    let alignment: GermanInterpretation.Alignment
    let proofs: [GermanInterpretation.Proof]
    let allExcluded: Bool

    /// A matching row can identify a sense that is also supported through a complete gloss.
    var uniqueReference: String? {
        guard indices.count == 1, let index = indices.first else {
            return nil
        }
        return proofs.first { $0.candidateIndex == index }?.canonicalReference
    }

    /// Restrict only the selected senses, retaining every raw posting for the independent result.
    var applicableReadings: [LexiconReading] {
        guard proofs.contains(where: { $0.number != nil }) else {
            return readings
        }
        return readings.flatMap { reading in
            reading.senses.map { sense in
                let restriction = sense.equivalents.compactMap(\.number).first
                let forms = reading.forms.filter { restriction == nil || restriction == $0.number }
                return LexiconReading(forms: forms, senses: [sense])
            }
        }
    }

    private let cueNumbers: Set<LexiconReading.Number>

    /// Distinguish an indexed direct match without changing the existing public enum's cases.
    var senseAlignment: String {
        if alignment == .reviewedTranslation && cueNumbers.isEmpty {
            return "equivalent"
        }
        return alignment.rawValue
    }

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
        morphology: [LexiconMorphology], enriched: Bool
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
            candidates: candidates, enriched: enriched)
        self.languages = effective
        self.readings = Self.annotate(readings, normalized: normalized, languages: effective, enriched: enriched)
        let native = candidates.filter { effective.contains($0.languageCode) }
        nativeCandidates = native
        let senses = self.readings.flatMap(\.senses)
        let links = Self.lemmaLinks(native, morphology: morphology)
        let matches = Self.match(
            self.readings, normalized: normalized, languages: effective, links: links, native: native)
        indices = matches.indices
        proofs = matches.proofs
        allExcluded = matches.excluded && matches.indices.isEmpty
        let matched = matches.indices.map { senses[$0] }
        nativeNumber = Self.consensus(
            native, matched: matched, normalized: normalized, languages: effective, links: links)
        cueNumbers = Set(matched.flatMap(\.cues).map(\.number))
        if indices.count > 1 {
            alignment = .ambiguous
        } else if !cueNumbers.isEmpty {
            alignment = .reviewedTranslation
        } else if let index = indices.first {
            if senses[index].matchesWholeGloss {
                alignment = .wholeGloss
            } else if matches.proofs.contains(where: { $0.candidateIndex == index && $0.path == "direct" }) {
                alignment = .reviewedTranslation
            } else {
                alignment = .inflectedLemma
            }
        } else {
            alignment = gloss == nil ? .notRequested : .unverified
        }
    }

    /// Rejects inconsistent strong constraints before considering individual readings.
    func conflicts(with hint: LexiconReading.Number?) -> Bool {
        cueNumbers.union([hint, nativeNumber].compactMap { $0 }).count > 1
    }

    // MARK: - Private

    /// Keep a single slot per sense regardless of how many paths reached it.
    private struct Matches {
        var indices: [Int] = []
        var proofs: [GermanInterpretation.Proof] = []
        var excluded = false
    }

    /// Resolve collisions across every evidence kind before applying caller hints or the display convention.
    private static func match(
        _ readings: [LexiconReading], normalized: String?, languages: Set<String>, links: Set<LexiconModelGloss>,
        native: [LexiconMorphology.Candidate]
    ) -> Matches {
        var matches = Matches()
        var index = 0
        for reading in readings {
            for sense in reading.senses {
                defer {
                    index += 1
                }
                let proofs = evidence(sense, index: index, normalized: normalized, languages: languages, links: links)
                guard
                    sense.matchesWholeGloss || !sense.cues.isEmpty || proofs.contains(where: { $0.number == nil })
                        || (sense.value.partOfSpeech == .noun
                            && sense.value.glosses.contains {
                                links.contains(
                                    .init(languageCode: $0.languageCode, text: LexiconModel.normalizedGloss($0.text)))
                            })
                else {
                    continue
                }
                matches.proofs.append(contentsOf: proofs)
                if let restriction = proofs.compactMap(\.number).first {
                    let linked = consensus(
                        native, matched: [sense], normalized: normalized,
                        languages: languages, links: links)
                    let incompatible = !reading.forms.isEmpty && !reading.forms.contains { $0.number == restriction }
                    if incompatible || (linked != nil && linked != restriction)
                        || sense.cues.contains(where: { $0.number != restriction })
                    {
                        matches.excluded = true
                        continue
                    }
                }
                matches.indices.append(index)
            }
        }
        return matches
    }

    /// A translation is a lexical relation. Its traversal may be direct or via an attested inflection.
    private static func evidence(
        _ sense: LexiconReading.Sense, index: Int, normalized: String?, languages: Set<String>,
        links: Set<LexiconModelGloss>
    ) -> [GermanInterpretation.Proof] {
        guard let normalized, !sense.equivalents.isEmpty else {
            return []
        }
        var proofs: [GermanInterpretation.Proof] = []
        for row in sense.equivalents {
            /// Retain the source keys independently for each matching path.
            func append(_ path: String) {
                proofs.append(
                    .init(
                        candidateIndex: index, canonicalReference: row.canonicalReference,
                        languageCode: row.languageCode, relation: row.kind, path: path,
                        proofIDs: row.proofIDs, number: row.number))
            }
            if row.number != nil {
                append("restriction")
            } else if languages.contains(row.languageCode) {
                if row.expression == normalized {
                    append("direct")
                }
                if links.contains(.init(languageCode: row.languageCode, text: row.expression)) {
                    append("inflectedLemma")
                }
            }
        }
        return proofs
    }

    /// Once a sense is linked, unrelated languages or homographs cannot supply its number.
    private static func consensus(
        _ native: [LexiconMorphology.Candidate], matched: [LexiconReading.Sense], normalized: String?,
        languages: Set<String>, links: Set<LexiconModelGloss>
    ) -> LexiconReading.Number? {
        let reviewed = Set(matched.flatMap(\.cues).map(\.languageCode))
        var exact: Set<String> = []
        var inflected: Set<LexiconModelGloss> = []
        for sense in matched {
            let additional = sense.equivalents.compactMap { row -> LexiconModelGloss? in
                guard row.number == nil else {
                    return nil
                }
                return LexiconModelGloss(languageCode: row.languageCode, text: row.expression)
            }
            for gloss in sense.value.glosses + additional where languages.contains(gloss.languageCode) {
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
        candidates: [LexiconMorphology.Candidate], enriched: Bool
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
                        || (enriched
                            && sense.equivalents.contains {
                                $0.number == nil && $0.languageCode == language && $0.expression == normalized
                            })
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
        _ readings: [LexiconReading], normalized: String?, languages: Set<String>, enriched: Bool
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
                    }, equivalents: enriched ? sense.equivalents : [])
            }
            return LexiconReading(forms: reading.forms, senses: senses)
        }
    }
}
