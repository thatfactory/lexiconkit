# German v4 plural coverage

Run this opt-in census with the immutable German v4 directory from Lexicon Models revision `aa82d7a417cafc59b978fff577b1acaf01079d85`.

```sh
GERMAN_V4_DIRECTORY=../lexicon-models/Models/German swift test --filter PluralCoverageTests
```

The test pins the full base and readings SHA-256 values before inspecting the version-specific key table. It counts each distinct lookup spelling once if at least one selected posting attests a nominative plural. It keeps all competing readings in the strict resolver. The 52,735 qualifying spellings include 152 with rare nominative plurals, of which 147 have only rare evidence for that pair.

With standalone nominative display and no gloss, 30,982 support `die`, 17,896 have competing forms and 3,857 have incomplete evidence. Supplying an oracle plural hint yields 48,878. That upper bound assumes prior knowledge of number. The census gives every spelling equal weight and measures structural coverage only.

At least one qualifying head supplies English on 52,726 spellings and Portuguese on 7,294. Generic Portuguese covers 7,267 and Brazilian Portuguese covers 79, with overlap. A gloss on a competing head without the qualifying form does not count.

## Optional equivalence index

Run the pinned baseline first. For the indexed comparison, set `EQUIVALENTS_DIRECTORY` to the complete pair of JSON files from a producer build. Run the same command with a separate valid manifest and index for each isolated stream or combined build. Leave the base and morphology directories fixed.

```sh
export GERMAN_V4_DIRECTORY=../lexicon-models/Models/German
export MORPHOLOGY_DIRECTORY=../lexicon-models/Models/Morphology
swift test -c release
EQUIVALENTS_DIRECTORY=../lexicon-models/Models/Equivalents swift test -c release
```

Confirm that `indexedCoverage` and `indexedProducerDistribution` ran in the second test log. The distribution test exercises both native packs, English alone, Portuguese alone and neither. It compares default interpretation to a second open with the optional index absent and checks independent grammar, exact matches and conflicts. The census includes each qualifying spelling once, retaining rare readings and all competitors. `equivalentSpellings` counts spellings with an indexed expression on a qualifying head. The four `additional` counts require the corresponding whole-gloss language to be absent on all qualifying heads. Portuguese combines generic and Brazilian evidence before comparing, so the two regional deltas can overlap. Restrictions do not contribute. These structural counts cannot predict the number of unambiguous article suggestions.

## Regional overlap and reviewed usage

The German v4 cohort contains 51,171 distinct qualifying lemma spellings. Generic-only evidence covers 7,215 spellings, regional-only evidence covers 27 and 52 have both. The union is 7,294. With v1, 45,424 still lack either Portuguese tag.

To compare a format 2 distribution, set VERIFICATION_DIRECTORY and VERIFICATION_SHA256 to its directory and trusted manifest digest alongside the three directories above. Run the release suite and check the indexed census. reviewedBrazilian counts qualifying spellings with at least one separately reviewed Brazilian expression. newExplicit and newBrazilian count previously absent regional evidence from upstream alone and the deduplicated combination respectively. missingPortuguese is the remaining gap after all installed streams. The overlap, rare readings, competing forms and strict totals must remain unchanged. The census includes no measure of regional preference or correctness on learner prompts.

Using the candidate verification-v2 manifest with SHA-256 `1389bf64974a174c86bbb020da2f617e2b5aee01cc4503ddab974bb1e20e85c4`, 3,304 qualifying spellings have reviewed usage. Eight gain explicit Brazilian evidence and 3,305 gain either kind of Brazilian evidence after deduplication. The Portuguese union grows from 7,311 to 9,068, leaving 43,667 without either tag. The original population still includes 3,857 incomplete and 17,896 competing spellings. Of 152 with rare readings, 147 have only rare readings.
