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
