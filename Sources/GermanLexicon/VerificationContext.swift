import Foundation
import LexiconKit

/// Only a complete, attested bilingual example may independently narrow.
struct VerificationContext {
    let outcome: GermanVerification.Context
    let selected: String?
    let cueID: String?

    init(
        example: GermanExample?, selection: String?, candidates: [LexiconReading], references: [String],
        paths: [GermanVerification.Path], languages: Set<String>, gloss: String?
    ) {
        let eligible = Set(paths.filter { $0.status == .compatible }.map(\.reference))
        var evidence: [(reference: String, id: String)] = []
        var contradiction = false
        if let example, example.unambiguous, example.gloss == gloss,
            let translation = example.translation, let language = example.languageCode, languages.contains(language)
        {
            for (index, reading) in candidates.enumerated() {
                for cue in reading.senses[0].contextCues where cue.languageCode == language {
                    if cue.german == example.german && cue.translation == translation {
                        evidence.append((references[index], cue.id))
                    } else if cue.german == example.german || cue.translation == translation {
                        contradiction = true
                    }
                }
            }
        }
        let match = evidence.count == 1 ? evidence.first : nil
        let target = selection ?? match?.reference
        if contradiction || (match != nil && selection != nil && match?.reference != selection)
            || target.map({ !references.contains($0) || (gloss != nil && !eligible.contains($0)) }) == true
        {
            outcome = .conflicting
            selected = nil
            cueID = nil
        } else if let target {
            outcome = (gloss == nil ? references.count : eligible.count) > 1 ? .narrowing : .corroborating
            selected = target
            cueID = match?.id
        } else {
            outcome = example == nil ? .absent : .inconclusive
            selected = nil
            cueID = nil
        }
    }
}
