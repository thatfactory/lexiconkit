# German v4 plural coverage

Run this opt-in census with the immutable German v4 directory from Lexicon Models revision `aa82d7a417cafc59b978fff577b1acaf01079d85`.

```sh
GERMAN_V4_DIRECTORY=../lexicon-models/Models/German swift test --filter PluralCoverageTests
```

The test pins the full base and readings SHA-256 values before inspecting the version-specific key table. It counts each distinct lookup spelling once if at least one selected posting attests a nominative plural. It keeps all competing readings in the strict resolver. The 52,735 qualifying spellings include 152 with rare nominative plurals, of which 147 have only rare evidence for that pair.

With standalone nominative display and no gloss, 30,982 support `die`, 17,896 have competing forms and 3,857 have incomplete evidence. Supplying an oracle plural hint yields 48,878. That upper bound assumes prior knowledge of number. The census gives every spelling equal weight and measures structural coverage only.

At least one qualifying head supplies English on 52,726 spellings and Portuguese on 7,294. Generic Portuguese covers 7,267 and Brazilian Portuguese covers 79, with overlap. A gloss on a competing head without the qualifying form does not count.
