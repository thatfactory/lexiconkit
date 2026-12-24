import Foundation
import LexiconKit

/// Joins target noun forms only within their own lemma and language.
struct VerificationRequest {
    typealias Path = GermanVerification.Path
    typealias Number = LexiconReading.Number
    let gloss: String?
    let languages: Set<String>
    let fallback: Bool
    let policy: GermanVerification.Policy
    let number: Number?
    let grammaticalCase: LexiconReading.Case?
    let standalone: Bool
    let morphology: [LexiconMorphology]

    /// These source fields attest only the exact nominative singular spelling.
    func competitors(_ readings: [LexiconReading]) -> [LexiconReading.Competitor] {
        guard number != .plural, grammaticalCase == nil || grammaticalCase == .nominative else { return [] }
        return Set(readings.flatMap(\.senses).flatMap(\.competitors)).sorted {
            [$0.lemma, $0.gender.rawValue, $0.recordSHA256].lexicographicallyPrecedes(
                [$1.lemma, $1.gender.rawValue, $1.recordSHA256])
        }
    }

    func article(_ groups: [LexiconReading]) -> GermanArticle {
        GermanArticle.resolve(groups, numberHint: number, caseHint: grammaticalCase, standaloneNominative: standalone)
    }

    func grammar(_ candidates: [LexiconReading], paths: [Path], uncertain: [Path], german: GermanVerification.Grammar)
        -> GermanVerification.Grammar
    {
        guard !paths.isEmpty else { return german }
        let linked = Set(paths.map(\.candidateIndex))
        if uncertain.contains(where: { !linked.contains($0.candidateIndex) }) {
            return .init(.abstain(.unknown, .incompleteEvidence))
        }
        let selected = paths.map { path in
            let reading = candidates[path.candidateIndex]
            return LexiconReading(
                forms: reading.forms.filter { path.numbers.contains($0.number) }, senses: reading.senses)
        }
        let resolved = article(selected)
        let source = resolved.number == german.number ? german.numberSource : "translationForm"
        return .init(resolved, numberSource: source)
    }

    /// A qualified sibling can veto an automatic article without becoming translation evidence.
    func unresolvedRival(_ candidates: [LexiconReading], paths: [Path], grammar: GermanVerification.Grammar) -> Bool {
        guard grammar.status == .resolved else { return false }
        let linked = Set(paths.map(\.candidateIndex))
        for (index, reading) in candidates.enumerated() where !linked.contains(index) {
            let sense = reading.senses[0]
            guard sense.value.partOfSpeech == .noun else { continue }
            for path in paths where path.languageCode == "en" {
                let key = LexiconModel.normalizedGloss(path.expression)
                guard
                    sense.value.glosses.contains(where: { gloss in
                        gloss.languageCode == "en" && LexiconModel.normalizedGloss(gloss.text).hasPrefix(key + " (")
                    })
                else { continue }
                if reading.forms.isEmpty { return true }
                let alternative = GermanArticle.resolve(
                    [reading], numberHint: grammar.number, caseHint: grammar.grammaticalCase)
                if alternative.status != .conflict && alternative.article != grammar.article { return true }
            }
        }
        return false
    }

    func prefer(_ paths: [Path]) -> [Path] {
        guard fallback, languages.contains("pt-BR"), !languages.contains("pt") else { return paths }
        let exact = paths.filter { $0.languageCode == "pt-BR" }
        if exact.contains(where: { $0.status != .incomplete }) { return paths.filter { $0.languageCode != "pt" } }
        return paths.filter { $0.languageCode != "pt-BR" }
    }

    func paths(_ reading: LexiconReading, index: Int, reference: String) -> [Path] {
        guard let gloss, let sense = reading.senses.first, sense.value.partOfSpeech == .noun else { return [] }
        let key = LexiconModel.normalizedGloss(gloss)
        var result: [Path] = []
        func add(
            _ word: String, _ language: String, _ relation: String, _ proofs: [String],
            row: VerificationIndex.Row? = nil,
            canonical: String? = nil, cue: Number? = nil
        ) {
            let generic = language == "pt" && !languages.contains("pt") && fallback && languages.contains("pt-BR")
            guard languages.contains(language) || generic else { return }
            if row?.region == "reviewedForBrazil" && policy != .brazilianUsage { return }
            let normalized = LexiconModel.normalizedGloss(word)
            let restriction =
                sense.equivalents.compactMap(\.number).first
                ?? sense.verification.first(where: {
                    $0.languageCode == language && LexiconModel.normalizedGloss($0.expression) == normalized
                        && $0.numberRestriction != nil
                        && ($0.region != "reviewedForBrazil" || policy == .brazilianUsage)
                })?.numberRestriction
            let direct = key == normalized
            let plural = row?.plural.map { LexiconModel.normalizedGloss($0) == key } == true
            let regional = language == "pt-BR"
            let native = regional && policy == .brazilianUsage ? "pt" : language
            var numbers = Set<Number>()
            var morphologyLanguage: String?
            if let cue, direct {
                numbers.insert(cue)
            } else if row?.numberRestriction == .singular && direct {
                numbers.insert(.singular)
            } else if row?.plural != nil {
                if direct { numbers.insert(.singular) }
                if plural { numbers.insert(.plural) }
            } else if word == word.lowercased() || word == gloss {
                for pack in morphology where pack.languageCode == native {
                    for form in pack.lookup(gloss) where LexiconModel.normalizedGloss(form.lemma) == normalized {
                        if direct {
                            numbers.formUnion(form.numbers)
                        } else if form.numbers.contains(.plural)
                            && pack.lookup(word).contains(where: {
                                $0.lemma == form.lemma && $0.numbers.contains(.singular)
                            })
                        {
                            numbers.insert(.plural)
                        }
                    }
                }
                if !numbers.isEmpty { morphologyLanguage = native }
            }
            guard direct || plural || !numbers.isEmpty else { return }
            var phraseHead: GermanVerification.PhraseHead?
            if direct, relation == "wholeGloss", numbers.isEmpty, restriction == nil,
                let head = GermanVerification.PhraseHead.singular(word, language: native, morphology: morphology)
            {
                numbers.insert(.singular)
                phraseHead = head
            }
            let region: GermanVerification.Regional =
                regional
                ? (row?.region == "reviewedForBrazil" ? .reviewedForBrazil : .explicitBR)
                : (generic ? .genericFallback : (language == "pt" ? .genericOnly : .unavailable))
            let status: Path.Status
            if numbers.isEmpty || reading.forms.isEmpty {
                status = .incomplete
            } else {
                let allowed = reading.forms.filter { form in
                    numbers.contains(form.number) && (restriction == nil || restriction == form.number)
                        && (number == nil || number == form.number)
                        && (grammaticalCase == nil || grammaticalCase == form.grammaticalCase)
                }
                let noDisplay =
                    standalone
                    && (!allowed.contains { $0.grammaticalCase == .nominative }
                        || (grammaticalCase != nil && grammaticalCase != .nominative))
                status = allowed.isEmpty || noDisplay ? .conflict : .compatible
                if status == .compatible { numbers = Set(allowed.map(\.number)) }
            }
            let path = Path(
                candidateIndex: index, reference: reference, languageCode: language, expression: word,
                relation: relation,
                canonicalReference: row?.canonicalReference ?? canonical, morphologyLanguage: morphologyLanguage,
                lemma: word,
                domain: row?.domain, register: row?.register, region: region, proofIDs: proofs,
                rivals: row?.rivals ?? [],
                numbers: numbers.sorted { $0.rawValue < $1.rawValue }, status: status, phraseHead: phraseHead)
            if !result.contains(path) { result.append(path) }
        }
        for (position, gloss) in sense.value.glosses.enumerated() {
            add(gloss.text, gloss.languageCode, "wholeGloss", ["\(reference):gloss:\(position)"])
        }
        for (position, cue) in zip(sense.cueOffsets, sense.cues) {
            add(cue.text, cue.languageCode, "reviewedCue", ["\(reference):cue:\(position)"], cue: cue.number)
        }
        for item in sense.equivalents where item.number == nil {
            add(item.expression, item.languageCode, item.kind, item.proofIDs, canonical: item.canonicalReference)
        }
        for item in sense.verification {
            add(item.expression, item.languageCode, item.relation, item.proofIDs, row: item)
        }
        return result
    }
}
