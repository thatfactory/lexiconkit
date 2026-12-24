---
name: lexicon-compatibility
description: Verify installed distributions and delivery gates before each LexiconKit PR, update or release.
---

# Reader compatibility audit v1

Run alongside agent-guidelines-audit. Describe the affected API, parser, encoding or workflow, supported formats and optional configurations. From a clean committed head, use the actual PR base SHA.

1. Run `swift Scripts/Compatibility.swift audit "$base"`. Review both sides of renames and all deletions. Only a printed documentation-only decision permits skipping the deeper PR run.
2. Follow [installed verification](../../../Evaluation/Compatibility.md) and run `swift Scripts/Compatibility.swift installed "$objects"`. Attach the exact pairs, external digests and executed identities. A missing input, disabled test, unsupported component, unavailable private access or ambiguous result blocks readiness.
3. Review any workflow digest change against the complete trigger, trusted access, execution and aggregate logic. Check that the GitHub Actions Review policy check is required, including after merge. For publication run the release operation in the linked procedure even for documentation-only changes. Record the tested head and repeat after any change.
