<p align="center">
  <a href="https://developer.apple.com/swift/"><img alt="Swift Version" src="https://img.shields.io/badge/Swift-6.4-ea7a50.svg?logo=swift&logoColor=white"></a>
  <a href="https://developer.apple.com/xcode/"><img alt="Xcode Version" src="https://img.shields.io/badge/Xcode-27-50ace8.svg?logo=xcode&logoColor=white"></a>
  <a href="https://forums.swift.org/t/introducing-anyappleos/85728"><img alt="Platforms" src="https://img.shields.io/badge/AnyAppleOS-26%2B-lightgrey.svg?logo=apple&logoColor=white"></a>
  <a href="https://developer.apple.com/documentation/xcode/swift-packages"><img alt="SPM" src="https://img.shields.io/badge/SPM-ready-b68f6a.svg?logo=gitlfs&logoColor=white"></a>
  <a href="https://thatfactory.github.io/lexiconkit/documentation/lexiconkit/"><img alt="DocC" src="https://img.shields.io/badge/DocC-documentation-0288D1.svg?logo=bookstack&logoColor=white"></a>
  <a href="https://en.wikipedia.org/wiki/MIT_License"><img alt="License" src="https://img.shields.io/badge/License-MIT-67ac5b.svg?logo=googledocs&logoColor=white"></a>
  <a href="https://github.com/thatfactory/lexiconkit/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/thatfactory/lexiconkit/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/thatfactory/lexiconkit/actions/workflows/release.yml"><img alt="Release" src="https://github.com/thatfactory/lexiconkit/actions/workflows/release.yml/badge.svg"></a>
</p>

# LexiconKit

LexiconKit is a reusable, UI-agnostic domain package for personal vocabulary collections and immutable lexical model lookup.

LexiconKit provides persistence-friendly vocabulary values plus a synchronous, language-neutral reader for versioned packed lexicon artifacts. Translation, fuzzy or semantic inference, language-specific display articles, exercises, persistence frameworks, synchronization, and UI remain outside its boundary.

```swift
let entry = LexiconEntry(
    term: LexiconTerm(
        text: "Haus",
        languageCode: "de",
        grammaticalGender: .neuter
    ),
    definitions: [
        LexiconDefinition(
            text: "house",
            languageCode: "en",
            source: .user
        )
    ]
)
```

Open a bundled model lazily and perform exact lemma or inflected-form lookup without deserializing the corpus:

```swift
let model = try LexiconModel(
    contentsOf: modelURL,
    manifestURL: manifestURL
)
let result = try model.matchSense(
    for: "See",
    gloss: "lake",
    languageCodes: ["en"]
)
```

## Surface forms and German articles

Pass an optional companion to retrieve source case and number in groups by lexeme. This opt-in path verifies the base digest, companion integrity and posting layout at open. Pin the companion checksum from the producer report during installation. A checksum supplied by a file alone cannot authenticate its origin. Keep both files immutable while mapped.

```swift
import GermanLexicon
import LexiconKit

let model = try LexiconModel(contentsOf: modelURL, manifestURL: manifestURL, readingsURL: companionURL)
if let groups = try model.readings(for: term, gloss: gloss, languageCodes: ["pt", "en"]) {
    let result = GermanArticle.resolve(groups, filterByGloss: true, standaloneNominative: true)
    // Inspect result.status, candidateIndices and feature sources before using result.article.
}
```

The independent `GermanLexicon` product applies German definite article rules. The reader remains language-neutral. Omitting the companion yields nil readings. An unknown term yields an empty list with the companion. A missing or corrupt explicitly selected companion throws during initialization. Empty forms supply no evidence. Reviewed cues are language-tagged, sense-specific translations with number. They leave `matchSense` unchanged. Restrict results by a gloss only when one was supplied. Case and number hints constrain attested forms. A standalone display convention can select nominative once number is known. Keep learner overrides separate from source evidence.

### Independent interpretation

Use `GermanInterpretation` to retain a German analysis even if the meaning has no match. The existing `GermanArticle.resolve` keeps its strict filtering behavior.

```swift
let answer = try GermanInterpretation.resolve(
    in: model, term: "Kunden", gloss: "Clientes", languageCodes: ["pt-BR"],
    fallbackToPortuguese: true, standaloneNominative: true)
```

With the German v4 companion, `answer.independent` is ambiguous. A reviewed generic Portuguese cue selects a masculine sense and plural number. The standalone display selects nominative, so `answer.recommendation?.article` is `"die"`. Exact language selection is the default. The fallback replaces a requested `pt-BR` with `pt` only when regional evidence is absent and generic evidence exists. It never searches Brazilian-only translations for a generic Portuguese request. Inspect `requestedLanguages`, `effectiveLanguages` and `usedFallback` separately from the interface locale.

Read `alignment` as a lexical link before form checks. Check `recommendation` for conflicts and `strength` for the scope of any suggestion. Only `verified` indicates one supported sense and a compatible article. A `grammarOnly` article cannot verify the supplied meaning. A `conditional` suggestion requires human interpretation. Missing readings yield nil, an unknown term yields `noTerm`, and an applicable head without forms yields `incompleteEvidence`. Preserve the original forms, genders, candidate order and alternatives in `readings`.

### Optional native noun indexes

LexiconKit 0.5.0 and later accept schema 1 noun packs (`TFMORP01`). The German v4 base and reading companion stay unchanged. Pin each selected pair of pack and manifest digests to a trusted distribution, keep its attribution and license, and store the files together in a versioned immutable directory. Open only the languages available to the host. A missing, corrupt, swapped or incompatible explicitly selected file throws. Leaving out an index preserves the independent interpretation without that language's morphology. For strict comparisons keep using `GermanArticle.resolve`.

```swift
let english = try LexiconMorphology(
    contentsOf: directory.appending(path: "en.morphology"),
    manifestURL: directory.appending(path: "en.json"), languageCode: "en")
let girls = try GermanInterpretation.resolve(
    in: model, term: "Mädchen", gloss: "girls", languageCodes: ["en"],
    standaloneNominative: true, morphology: [english])
```

With a native plural analysis of “girls” linked to the attested singular lemma “girl”, the existing English gloss of one German sense supports `inflectedLemma`. The whole-gloss match stays false. The standalone article is `die` and the lemma remains neuter. A plural “bananas” can conditionally constrain number without establishing the meaning of “Häuser”. Invariant nouns, competing number analyses, unverified translations and unfilled form tables can leave the question open. The policy never splits definitions, infers a missing inflection from spelling or synthesizes case-number pairs.

Use `GermanInterpretation.numberSource` to distinguish `nativeMorphology` from the existing sources. When native morphology alone selected the number, `recommendation.numberSource` is nil because the strict `GermanArticle.Source` vocabulary is unchanged. Check `recommendation.caseSource` independently. `nativeCandidates` retains all applicable analyses, including alternatives and source qualifiers.

For the [German v4 coverage census](Evaluation/PluralCoverage.md) set `GERMAN_V4_DIRECTORY`. Also set `MORPHOLOGY_DIRECTORY` to a directory with `en` and `pt` pack and manifest pairs to exercise the optional production compatibility tests with `swift test -c release`. The package ships no dictionary data.

### Opt-in sense equivalents

LexiconKit 0.6.0 supports an optional version 1 sense-equivalence index. Pass the directory containing `manifest.json` and `index.json` alongside the exact model and readings. Keep the producer’s source lock, attribution, modification notice and license with the distribution. Pin all file digests independently. The reader checks the base, readings, source lock binding, normalization version, index digest, counts, ordering and per-sense anchors before opening. Only a trusted external manifest pin authenticates the producer’s rules and provenance decisions. A missing or corrupt explicitly selected pack fails the open. Omit the directory for the original behavior. `model.hasEquivalents` distinguishes those installations from a loaded pack with no matching link.

```swift
let indexed = try LexiconModel(
    contentsOf: modelURL, manifestURL: manifestURL, readingsURL: companionURL,
    equivalentsDirectory: equivalentsDirectory)
let result = try GermanInterpretation.resolve(
    in: indexed, term: "Füße", gloss: "feet", languageCodes: ["en"],
    standaloneNominative: true, morphology: [english], enriched: true)
```

With a matching index, the head expression “foot” in “foot (body part)” and an independently supported native plural can reach that sense. A source restriction excludes the singular-only unit of length. Restrictions apply across matching paths and never identify a meaning on their own. Hints constrain grammar after lexical collisions have been evaluated. Two viable senses still prevent a verified article even if both would use the same article. Without a supplied meaning the ordinary German result stands.

Read `senseAlignment` for the precise link. It reports `equivalent` for a direct indexed match and `inflectedLemma` for native traversal. The existing `alignment` enum groups direct equivalents with `reviewedTranslation` for exhaustive-switch compatibility. In `proofs`, check each full-list `candidateIndex`, `canonicalReference`, `proofIDs`, `languageCode`, `relation` and `path`. A `restriction` proof also carries a German number and can explain an excluded candidate. `acceptedSenseReference` identifies a uniquely verified indexed sense when the matching proofs carry its reference. Whole-gloss and cue matches outside the index still use the original candidate indices. Inspect `strength` and the recommendation before using any article.

The original initializers, strict filtering, public enums, vocabulary encodings and independent overloads remain compatible. Loading the optional index alone leaves these decisions unchanged. Pass `enriched: true` to opt in. Equivalent rows never alter lookup order, original glosses, whole-gloss filtering or the independent German result. Use [the coverage checks](Evaluation/PluralCoverage.md) to compare a full pack, an isolated producer stream and a bare installation with any supported combination of native noun packs.

### Multilingual verification

Use a separate, externally pinned format 2 directory for scoped translation and usage evidence. The new initializer accepts both optional directories independently. Omit a directory and its pin together. A partial installation, digest mismatch, dangling proof, wrong model or unsupported scope fails the open. Keep the files immutable. Select the same source revision and notices as the distributor.

```swift
let model = try LexiconModel(
    contentsOf: modelURL, manifestURL: manifestURL, readingsURL: readingsURL,
    equivalentsDirectory: equivalentsDirectory,
    verificationDirectory: verificationDirectory, verificationManifestSHA256: trustedManifestDigest)
let readings = try model.readings(for: "Häuser", gloss: "casas", languageCodes: ["pt-BR", "pt"]) ?? []
let result = GermanVerification.resolve(
    readings: readings, gloss: "casas", languageCodes: ["pt-BR"],
    fallbackToPortuguese: true, regionalPolicy: .brazilianUsage,
    standaloneNominative: true, morphology: nativeIndexes)
```

With a compatible reviewed building link, this example permits die Häuser and the separately queried singular das Haus. An unknown intended meaning remains possible. Require combined before pairing an article and translation. Read german for independent grammar and grammar for the retained readings. The standalone nominative is a display convention. A caller selection constrains the response without independently proving a sense. Paths carry model-scoped references, source keys, exact expressions, form evidence, rivals and restrictions. References prefixed with v4 belong to the exact German v4 bytes. Synthetic local references apply only to the supplied list. Apply limits to the response after resolution.

| Resources or option | Effect on the new decision |
| --- | --- |
| Neither native index | Reviewed form pairs and matching number cues remain available. A bare whole gloss without number evidence cannot establish surface agreement. |
| English only | Adds English noun analysis. No Portuguese inflection is inferred from English. |
| Portuguese only | Adds generic Portuguese analysis. Only brazilianUsage may join that morphology to an independently attested regional lemma. |
| Both native indexes | Each analysis remains attached to its own language and lemma. Inflected phrases require an attested complete form pair. |
| Equivalents omitted | No v1 links or v1 number restrictions. |
| Verification omitted | No format 2 links, reviewed regional usage, outside gender evidence or example cues. The remaining capabilities are independent. |
| upstreamOnly | Default. Exact pt-BR excludes reviewed usage. Generic Portuguese requires explicit fallback or inclusion in the filter. |
| brazilianUsage | Admits reviewed regional evidence. A contradictory regional path prevents fallback. Generic fallback cannot establish Brazilian usage. |

A German noun can have a gender absent from the packed readings. For an exact nominative singular headword, the optional index records conflicting gender evidence from a German Wiktionary article or a gender statement on a German Wikidata noun with the same attested form. `competitors` gives the source ID, record digest, zero-based form position, gender, lemma and a packed head offset for comparison. These records cannot be selected as senses. Check `competitorCount` and `competitorsTruncated` independently of candidate paging. The reason `unrepresentedGender` warns that a material alternative survives. It prevents a unique claim and withholds an affected automatic article even when the pair has an attested use. A caller can still constrain the display to a specific packed reading. An explicit plural or a different case excludes this singular evidence.

The optional `phraseHead` describes singular agreement for an exact lowercase whole gloss without a native whole-phrase analysis. It records the native language, head lemma, zero-based word index, source and rule. Supported structures are two English singular nouns with the head last or noun complements with the head first and of, de, da or do as the middle word. Both nouns need native evidence. Competing head numbers, variants and rare analyses prevent this inference. The translation still requires the entire expression. This rule cannot introduce a synonym or supply a plural.

A bounded GermanExample may supply a corresponding English or Portuguese sentence. Half-open UTF-8 byte ranges must select complete target tokens. Unsupported or repeated targets without a unique binding leave the ordinary analysis unchanged. Automatic context inference requires an exact reviewed bilingual cue. The standard pack has no active cues. Never serialize or log example text.

## Documentation

API documentation is published with DocC after a GitHub release. See the [LexiconKit documentation](https://thatfactory.github.io/lexiconkit/documentation/lexiconkit/).

## Runtime diagnostics

LexiconKit logs privacy-safe model, equivalence, verification and morphology index open outcomes through its package-local gateway, subsystem `com.thatfactory.lexiconkit`, and canonical 📖 prefix. It never logs model paths, lookup terms, glosses, or vocabulary content. Individual lookups remain silent.

## Requirements

- Swift 6.4
- Xcode 27
- Apple platform versions shown in the badge above
- Swift Package Manager

## Compatibility and release

[Installed verification](Evaluation/Compatibility.md) runs alongside fast fixture tests. It checks the oldest supported and current approved distributions and requires evidence that every selected Swift Testing identity passed. The package contains no model bytes.
