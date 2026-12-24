import LexiconKit

/// Annotates all original senses while keeping whole-gloss and reviewed evidence independent.
struct GlossEvidence {
    let readings: [LexiconReading]
    let languages: Set<String>
    let indices: [Int]
    let cueNumbers: Set<LexiconReading.Number>
    let alignment: GermanInterpretation.Alignment

    var strength: GermanInterpretation.Strength {
        switch alignment {
        case .ambiguous: .conditional
        case .notRequested, .unverified: .grammarOnly
        case .reviewedTranslation, .wholeGloss: .verified
        }
    }

    /// A fallback can replace only an explicitly requested regional language with no regional evidence.
    init(readings: [LexiconReading], gloss: String?, languages: Set<String>, fallback: Bool) {
        let normalized = gloss.map(LexiconModel.normalizedGloss)
        let allSenses = readings.flatMap(\.senses)
        var effective = languages
        if let normalized, fallback, languages.contains("pt-BR"), !languages.contains("pt"),
            !Self.hasEvidence(in: allSenses, gloss: normalized, language: "pt-BR"),
            Self.hasEvidence(in: allSenses, gloss: normalized, language: "pt")
        {
            effective.remove("pt-BR")
            effective.insert("pt")
        }
        self.languages = effective
        self.readings = readings.map { reading in
            let senses = reading.senses.map { sense in
                LexiconReading.Sense(
                    value: sense.value,
                    matchesWholeGloss: sense.value.glosses.contains {
                        effective.contains($0.languageCode) && LexiconModel.normalizedGloss($0.text) == normalized
                    },
                    cues: sense.cues.filter {
                        effective.contains($0.languageCode) && LexiconModel.normalizedGloss($0.text) == normalized
                    })
            }
            return LexiconReading(forms: reading.forms, senses: senses)
        }
        let senses = self.readings.flatMap(\.senses)
        indices = senses.indices.filter {
            senses[$0].matchesWholeGloss || !senses[$0].cues.isEmpty
        }
        cueNumbers = Set(senses.flatMap(\.cues).map(\.number))
        if indices.count > 1 {
            alignment = .ambiguous
        } else if !cueNumbers.isEmpty {
            alignment = .reviewedTranslation
        } else if !indices.isEmpty {
            alignment = .wholeGloss
        } else {
            alignment = gloss == nil ? .notRequested : .unverified
        }
    }

    /// Checks one language without considering the interface locale or another language's matches.
    private static func hasEvidence(in senses: [LexiconReading.Sense], gloss: String, language: String) -> Bool {
        senses.contains { sense in
            sense.cues.contains {
                $0.languageCode == language && LexiconModel.normalizedGloss($0.text) == gloss
            }
                || sense.value.glosses.contains {
                    $0.languageCode == language && LexiconModel.normalizedGloss($0.text) == gloss
                }
        }
    }
}
