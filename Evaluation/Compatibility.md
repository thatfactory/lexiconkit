# Installed verification

The first verified pair is LexiconKit 0.7.0 at `e3a2b419362198e42cf1d854c7fbe69132e4b02c` and verification-v2 at `a935532bfea1975746543f257aa0fcff232b95f8`. The [frozen inventory](verification-v2.json) was computed from that commit before the producer shipped inventories. The [external pins](Distributions.json) authenticate the inventory and the commit separately. The oldest pin preserves that distribution and its census. The current pin exercises the [January 2027 refresh](https://github.com/thatfactory/lexicon-models/pull/50) with the same reader. Advance only current by reviewed PR after producer acceptance. Future commits carry Distribution.json. Inventory v1 describes German format 1 with readings, native en and pt format 1, Equivalents 1 and Verification 2 under normalization contract 3. A format or file-set change needs a reader test and contract review.

Use a private temporary object store with authorized read access. Never execute producer code in this checkout. From the reader root run

~~~sh
set -euo pipefail
objects="$(mktemp -d)"
git init --bare "$objects"
jq -er '[.oldest.commit, .current.commit] | unique[]' Evaluation/Distributions.json |
while read -r revision; do
  git -C "$objects" fetch --no-tags --depth=1 git@github.com:thatfactory/lexicon-models.git "$revision"
done
swift Scripts/Compatibility.swift audit "$base"
swift Scripts/Compatibility.swift installed "$objects"
~~~

The harness extracts only pinned Git objects to disposable directories. It checks file sizes, digests and source bindings before opening. Historical tests alone depend on the exact census and proof IDs. The producer may overlay this reviewed test harness, Evaluation pins and GermanLexiconTests on a clean export of the exact released package, preserving Sources and Package.swift. Run

~~~sh
swift Scripts/Compatibility.swift candidate "$distributionRoot" "$externallyRecordedInventorySHA256"
swift Scripts/Compatibility.swift extension "$threePackedFixtures"
~~~

The candidate root includes Models, both DataSources locks and Distribution.json. The extension requires before, added and withdrawn directories. Test events must show passes for the complete selection.

## Release procedure

Before tagging or publishing, run both audits and invoke the following from the clean release commit with the same object store. Require exit zero, record the printed commit and test identities, and publish only that commit. Any change invalidates this evidence. The published release workflow reruns against the tag before DocC deployment.

~~~sh
swift Scripts/Compatibility.swift release "$objects"
~~~

The PR, main and release Test jobs use APP_CLIENT_ID and APP_PRIVATE_KEY to request a short-lived GitHub App token scoped to thatfactory/lexicon-models with Contents read. Only the Git fetch step receives the token. Fetch does not persist credentials. The app action revokes its token during cleanup. Never approve fork workflows on persistent runners. Only trusted same-repository authors are eligible. Untrusted changes require isolated review and remain blocked. Never attach private models or the object directory to public logs or artifacts. Remove the temporary object store after verification.

The workflow checksums cover full trigger and job definitions, including conditionals. After verifying an intentional workflow change, regenerate them from the root with

~~~sh
shasum -a 256 .github/workflows/{ci-pr,ci,release}.yml > Evaluation/workflows.sha256
~~~
