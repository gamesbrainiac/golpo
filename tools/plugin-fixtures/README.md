# plugin-fixtures

Deterministic generator of plugin package test fixtures (task PLG-109).

```
make plugin-fixtures
# or: fvm dart run tools/plugin-fixtures/bin/generate.dart --out <dir>
```

`make plugin-fixtures` writes into `packages/golpo_plugin_host/test/fixtures/packages/`
(committed; about 270 KB). The output is byte-for-byte reproducible: keys derive
from fixed labels, Ed25519 signatures are deterministic, zip timestamps are fixed
and entries are written in a fixed order. `test/security/fixture_generation_test.dart`
fails when two runs differ or when the committed files are stale.

`bin/sign_revocation_list.dart` signs the shipped revocation list
(`packages/golpo_plugin_host/assets/trust/revoked.json`, PLG-503) with the TEST
ONLY first-party key or the seed file of a throwaway key. The owner's key signs it
with `tools/release/sign-first-party.sh revocations`; see `docs/first-party-key.md`.

## What it produces

| Path | Content |
| --- | --- |
| `keys/keys.json` | TEST ONLY key pairs: label, role, seed, key id |
| `keys/keyring.json` | the keyring tests inject (first-party key, one pinned unverified key) |
| `good/*.golpo`, `good.json` | packages that must be accepted, with the expected trust |
| `corpus/*.golpo`, `corpus.json` | hostile packages, each with `{file, description, expectedCode}` |
| `sign-in/manifests.json` | manifests with `permissions.signIn`, valid and invalid, each with the expected validation result (PLG-117; for tasks 1.18 and 1.21) |
| `signature-responses/responses.json` | canned answers to the `signature` request of an unpacked package, each with the expected outcome (PLG-117; for tasks 1.19 and 1.21). `maxSignatureBytes` is the host's limit from `policy.dart` (16 KB); the spec sets no number of its own |

`make plugin-fixtures` also writes `packages/golpo_plugin_host/test/fixtures/unpacked/`
(`bin/generate_unpacked.dart`, task PLG-115; a directory of its own so the
corpus keeps its 300 KB budget): one directory per unpacked package holding
the files a web host serves beside `manifest.json` (a missing `signature`
answers not found), and `unpacked.json` with each item's `expectedTrust` or
`expectedCode` after `UnpackedSource.stage` and
`UnpackedPackageValidator.validate`. `test/install/unpacked_validation_test.dart`
fails when the committed files are stale, when the set grows past 64 KB, and
when any item differs from its expectation or from the archive path given the
same files.

**The keys are TEST ONLY.** Their seeds are public in `keys.json`; they must
never appear in a real keyring or be used to sign a real package.

`packages/golpo_plugin_host/test/security/package_corpus_test.dart` runs every
corpus file through `ArchiveReader.readFile` then `PackageVerifier.verify`,
asserting the exact code, an empty staging area and no writes outside it, and
every good package for acceptance with the expected trust. It fails if a file
and an index entry do not match one to one.

The zip writer (`ZipEntry`, `buildZip`), the test signer (`TestSigningKey`) and
the manifest helpers live in `lib/` of this package and are shared with the
host's unit tests (`packages/golpo_plugin_host/test/support/` re-exports them).
The writer has its own CRC-32, so the reader under test never checks its own
code's output.

## Adding a corpus item

1. In `lib/generator.dart`, `_corpus`, call
   `add(name, description, PackageErrorCode.<code>, bytes)`. Build `bytes`
   from `signed`, `unsigned` or `_entries(...)` and `buildZip` (every header
   field of `ZipEntry` can be overridden to make malformed archives).
2. Take the expected code from what the code under test returns after reading
   it (`archive_reader.dart`, `package_verifier.dart`), not from the test.
3. `make plugin-fixtures`, then
   `cd packages/golpo_plugin_host && fvm dart test test/security`.
4. If the pipeline accepts the item or returns another code than it should, do
   not change the expectation: record the item in `_findings` of
   `package_corpus_test.dart` (an expected failure that starts failing once
   the pipeline is fixed) and report it.

Keep the folder under 300 KB: bombs are tiny when deflated, but do not add
incompressible payloads. An archive over the 5 MB limit is not in the corpus
for that reason; the reader's size checks on it are unit tested.

## Language-neutral vectors

`make plugin-fixtures` also writes `tools/plugin-fixtures/vectors/manifest.json`,
`allowlist.json` and `package.json` (task PLG-120), and `canonical.json` (the
RFC 8785 bytes signatures cover, task REF-108): the shared contract between
the Dart host and the plugin SDK. The cases are written by hand in
`lib/vectors_*.dart` and serialised by `bin/generate_vectors.dart`
(`vectors_canonical.dart` also checks its hand-written expectations against the
host and refuses to write a file the host disagrees with);
`packages/golpo_plugin_host/test/install/vectors_test.dart` fails when the
committed files are stale. Schemas, encodings and the rule that changing an
expected verdict is a spec change: `vectors/README.md`.
