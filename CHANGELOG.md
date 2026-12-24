# Changelog

All notable changes to LexiconKit are documented here.

## 0.7.0 — 2026-12-24

### Added

- Added optional verification pack validation and an opt-in GermanVerification API for regional evidence, independent grammar, compatible forms, competing meanings, source-backed gender conflicts and bounded example controls. Large evidence arrays load in batches. Existing interpretation policies retain their behavior.

## 0.6.0 — 2026-12-24

### Added

- Open a verified version 1 sense-equivalence index alongside its exact model and reading companion. Strict and independent interpretations preserve their existing behavior.
- Opt in with `enriched: true` to combine direct and inflected equivalents with whole glosses and reviewed cues. Inspect `senseAlignment`, provenance proofs and any explicit number restrictions before using the recommendation.
- Compare indexed and original plural coverage with the same pinned German v4 corpus and partial native pack controls.

## 0.5.0 — 2026-12-24

### Added

- Open optional schema 1 native noun indexes with `LexiconMorphology`. Lookups retain collisions, invariant forms and source qualifications.
- Use `GermanInterpretation` to separate German evidence from meaning, apply explicit Brazilian-to-generic Portuguese fallback and distinguish verified, conditional and grammar-only articles. Existing strict methods, the German v4 base and its companion remain compatible.
- Reproduce the pinned German v4 coverage census and exercise selected English and Portuguese indexes with opt-in tests.

## 0.4.0 — 2026-12-24

### Added

- Open an optional digest-bound reading companion and query attested form pairs, rarity and sense-specific number cues. Existing base lookups and whole-gloss matching are unchanged.
- Use the independent `GermanLexicon` product to derive a definite article with explicit evidence, conditional hints and reasons for abstaining.

## 0.3.0 — 2026-09-21

### Added

- Add a memory-mapped, language-neutral lexicon model reader with synchronous exact term and gloss lookup.
- Add explicit model verification for CI and installed-resource integrity checks.

### Changed

- Adopt Agent Guidelines `0.0.34`.

## 0.2.0 — 2026-09-20

### Added

- Add optional, language-independent grammatical gender metadata to `LexiconTerm` with backward-compatible Codable behavior.

## 0.1.2 — 2026-09-19

### Changed

- Adopted Agent Guidelines `0.0.33` and the Swift package compiler-settings baseline.
- Declared Swift 6, warnings as errors, and the required upcoming language features for every package target.
- Made imports and existential types explicit where required by the stricter compiler policy without intentionally changing runtime behavior.

## 0.1.1 — 2026-09-13

### Changed

- Documented the package's deliberate no-event logging decision for its current pure-value API and reserved its future logging identity.

## 0.1.0 — 2026-09-13

### Added

- Added persistence-friendly vocabulary entries, terms, definitions, provenance, tags, opaque asset references, and explicit timestamps.
- Added Codable round-trip and identity tests for the complete vocabulary model.
