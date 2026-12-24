# ``LexiconKit``

Model persistence-friendly vocabulary values and query immutable lexical models without coupling consumers to UI, learning progression, or storage frameworks.

## Overview

LexiconKit models vocabulary independently from persistence, synchronization, user interface, and learning progression. Hosts decide how entries are validated, deduplicated, stored, synchronized, and presented.

Create a ``LexiconEntry`` from a ``LexiconTerm`` and one or more ``LexiconDefinition`` values. A term can carry an optional ``LexiconGrammaticalGender`` category without encoding a language-specific display article. Definitions retain their ``LexiconDefinitionSource`` so application-provided and user-provided content remain distinguishable after serialization. ``LexiconTag`` values and an optional ``LexiconAssetReference`` carry host-defined metadata without leaking application or media-framework types into the domain.

Vocabulary entry values are `Codable`, `Hashable`, and `Sendable`. Stable entry and definition identifiers plus explicit creation and modification timestamps let a host persist and merge values using its own policy.

``LexiconModel`` memory-maps a versioned immutable artifact and exposes synchronous exact term and gloss matching. The storage format, dense identifiers, and lookup indexes remain private. Opening the base model alone validates structural metadata without scanning the full corpus; ``LexiconModel/verifyArtifact(at:against:)`` provides the explicit full-checksum path for CI and resource installation.

## Reading a companion

Use ``LexiconModel/init(contentsOf:manifestURL:readingsURL:)`` to select an immutable companion verified against the actual base bytes. Pin its external digest before installation. This initialization reads both files for integrity. The two-argument initializer preserves the original lightweight path.

``LexiconModel/readings(for:gloss:languageCodes:)`` returns nil without a companion, an empty array for an unknown term and one group per selected posting otherwise. Each group keeps source case and number pairs together. Empty forms indicate missing evidence. The filter annotates matching whole glosses and reviewed number cues separately. It preserves all senses, including homographs. An exact gloss alone does not assert number. The separate GermanLexicon library can interpret these results for German nouns.

## Native noun forms

Use ``LexiconMorphology`` to open an optional, independently versioned schema 1 noun index. Supply the intended language code explicitly. The index checks its header, sorted records, source references, full checksum and projection against the external manifest before serving queries. Pin trusted distribution digests independently and keep the mapped files immutable. Host code can omit either language entirely. An explicit open fails for missing, corrupt or incompatible inputs.

```swift
let index = try LexiconMorphology(
    contentsOf: nounURL, manifestURL: nounManifestURL, languageCode: "pt")
let alternatives = index.lookup("cães")
```

``LexiconMorphology/lookup(_:)`` lowercases the complete input, collapses whitespace and normalizes to NFC. It returns every attested lemma, number set, provenance and rarity or variant flag. Accents remain significant. An empty list conveys no evidence. Number alone never proves a translation.

For German, pass one or more indexes to `GermanInterpretation.resolve` in the GermanLexicon library. It retains an independent analysis before narrowing by translation. A reviewed cue, exact whole gloss or attested singular lemma matching an entire same-language gloss can link a sense. Only a single supported alignment and compatible German forms yield a verified article. A grammar-only result makes no translation claim. Conditional results require human interpretation. Existing strict lookups and model files remain compatible.

## Optional sense equivalents

Use ``LexiconModel/init(contentsOf:manifestURL:readingsURL:equivalentsDirectory:)`` with a version 1 index and its exact base and companion. The directory supplies `index.json` and `manifest.json`. Pin the distribution digests before installation and preserve the producer’s attribution and license. A missing or invalid explicit pack fails initialization. Check ``LexiconModel/hasEquivalents`` to distinguish an omitted pack from an unknown expression.

```swift
let model = try LexiconModel(
    contentsOf: modelURL, manifestURL: manifestURL, readingsURL: readingsURL,
    equivalentsDirectory: equivalentsDirectory)
```

The optional rows attach to their original senses. They preserve lookup order, complete glosses and strict matches. In GermanLexicon, pass `enriched: true` to `GermanInterpretation.resolve` to use these rows. Inspect `senseAlignment`, the distinct relation and traversal path in `proofs`, and the final `strength`. Proofs include provenance keys and any explicit source restrictions. A lemma link alone supplies no number. A single supported sense, compatible form and resolved case and number are required for verification. A surviving competitor blocks verification even when both senses support the same article. Caller hints never establish meaning.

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

## Topics

### Entries

- ``LexiconEntry``
- ``LexiconTerm``
- ``LexiconGrammaticalGender``

### Definitions

- ``LexiconDefinition``
- ``LexiconDefinitionSource``

### Host-owned metadata

- ``LexiconTag``
- ``LexiconAssetReference``

### Lexical models

- ``LexiconModel``
- ``LexiconModelLookupResult``
- ``LexiconModelSense``
- ``LexiconModelGloss``
- ``LexiconPartOfSpeech``
- ``LexiconReading``
- ``LexiconMorphology``
