# Language-neutral plugin vectors

Test vectors for the rules that the Dart host (`golpo_core`,
`golpo_plugin_host`) and the plugin SDK (`packages/plugin_sdk`, TypeScript)
must apply identically: manifest validation, the network domain allowlist,
package checks and fetch safety. The same input must give the same verdict in
both. Tasks PLG-120 and PLG-313 of `add-plugin-runtime`; the SDK loads them in
`add-reference-plugins` 1.5 and 1.6, and its mock host runs `fetch-safety.json`
and `host-services.json` (task REF-113) in 1.13.

| File | Rules | Dart loader |
| --- | --- | --- |
| `manifest.json` | strict manifest reading, every manifest field rule, capability and permission consistency, sign-in domains, API compatibility | `packages/golpo_core/test/plugins/vectors_test.dart` |
| `allowlist.json` | pattern grammar and canonical form, list rules, host and URL matching | the same test |
| `package.json` | archive layout, entry names, sizes, hashes, signatures, manifest errors seen through the install pipeline | `packages/golpo_plugin_host/test/install/vectors_test.dart` |
| `canonical.json` | RFC 8785 canonical bytes of strictly read JSON (what signatures cover) | checked when generated (`lib/vectors_canonical.dart`); staleness in the same test |
| `fetch-safety.json` | `host.fetch`: refused and equivalent URLs, resolved-address classification, redirect targets and chains, request headers, methods, User-Agent | `packages/golpo_plugin_host/test/security/network_policy_test.dart` (loader `test/support/fetch_safety_vectors.dart`) and the plugin-host-api BDD steps |
| `host-services.json` | the `host` members a manifest is granted; `host.storage`, `host.secureStorage`, `host.settings` and `host.crypto` (random byte lengths, SHA-256 known answers, input cap, argument rules): key and value rules, quotas and byte accounting, entry limits, locked and unavailable secure stores, settings types and undeclared keys, per-plugin isolation | `packages/golpo_plugin_host/test/services/host_services_vectors_test.dart` (the real services) and `packages/plugin_sdk/test/mock-permissions.test.ts` (the SDK's mock host) |
| `contracts.json` | the validators of every entry-point result (search page, details, metadata candidates, account summary, acquire, progress pull and push, download descriptor, text page, text descriptor): what is kept (normalised), what is dropped or cut with its issue path and reason, what rejects the result and with which `plugin-fault` reason | the SDK's `packages/plugin_sdk/test/contracts.test.ts` (the Dart validators produce the file; `test/install/vectors_test.dart` checks it is current) |
| `sandbox-results.json` | the sandbox shim: the global surface, how returned values are serialised or refused (getters, proxies, cycles, holes, BigInt, symbols, limits), how arguments are read, thrown errors, stack and heap faults | `packages/golpo_plugin_host/test/native/sandbox_vectors_test.dart` (native shim) and `packages/plugin_sdk/test/harness-engine.test.ts` (the same shim compiled to WebAssembly) |

Everything here is plain UTF-8 JSON. A case has a unique `name`, a
`description` that says what it checks and where the spec states it, an input
and an `expected` verdict.

## Changing a verdict is a spec change

An `expected` value is the contract, not an observation. Never edit one to make
a test pass. If an implementation disagrees with a vector, either the
implementation is wrong, or the spec (`openspec/changes/add-plugin-runtime/
specs/plugin-package/spec.md`, `design.md`) must change first, then the vector,
then both implementations. A new rule gets a new case on both sides of its
boundary.

## Regenerating

The files are generated and committed; do not edit them by hand.

```
make plugin-fixtures
```

The cases are written in Dart, by hand and from the spec, in
`tools/plugin-fixtures/lib/vectors_manifest.dart`, `vectors_allowlist.dart`,
`vectors_package.dart`, `vectors_fetch_safety.dart` and
`vectors_host_services.dart`;
`bin/generate_vectors.dart` only serialises them (deterministically, two-space
indent, trailing newline; `fetch-safety.json` is pure ASCII, see below). Expected verdicts are
never computed by running the code under test (the one exception is `contracts.json`, see its section: the code under test is the Dart validators, which the SDK is held to). `package.json` also lists every
package of the committed fixture set. `vectors_test.dart` in `golpo_plugin_host`
fails when a committed file differs from what the generator writes, when a
loader meets an unknown member, and when an error code of `package_error.dart`
is neither raised by some vector nor excepted in `package.json`
(`coverageExceptions`).

## Content objects

Raw bytes are described without binary data:

```json
{ "text": "...", "padTo": 262144, "padByte": 32 }
```

Exactly one of `text` (UTF-8), `base64` (bytes) or `json` (a JSON value,
serialised compactly in UTF-8, member order kept) gives the base bytes.
`padTo`, when present, appends `padByte` (default 32, a space) until the
content is exactly that many bytes long. In a `json` value, a string that is
exactly `$sha256(<entry name>)` stands for the lowercase hex SHA-256 of that
archive entry's final bytes (`package.json` only; the manifest is the only
entry that refers to others).

## manifest.json

```
{ format, note, hostApiVersion, limits{...}, cases[...], apiCompatibility[...] }
```

`hostApiVersion` (`"1.0"`) and `limits` record what the cases assume. They
equal the Dart constants, and a test fails if the host changes them.

A case is `{ name, description, inputEncoding, input, expected }`.

- `inputEncoding: "json"`: `input` is the manifest as a JSON value. Serialise
  it compactly and run the pipeline on those bytes. Numbers with a fraction
  (`1.0`) must stay numbers.
- `inputEncoding: "bytes"`: `input` is a content object: the exact bytes of
  `manifest.json`. Used for everything that depends on raw text or bytes:
  duplicate keys, a byte order mark, invalid UTF-8, trailing data, surrogate
  escapes, integers outside the safe range, size and nesting limits.

The pipeline under test is what the installer does with `manifest.json`
bytes: read them strictly (at most 262144 bytes, UTF-8 without BOM, RFC 8259
JSON, no duplicate keys at any depth after unescaping, no lone surrogate
escapes, integers within 2^53-1, finite numbers, nesting at most 32 with the
top-level object counting 1, top level an object), then apply every manifest
rule. It does not include the hash declaration check and the signature, which
`package.json` covers (a manifest without `bundle.sha256` is
`manifest.missing-field` here and `package.hash-missing` in a package).

`expected` is either

```json
{ "ok": true, "normalized": { "network": ["..."], "signIn": ["..."] } }
```

(`normalized` is optional: the canonical forms of the permission lists the
host records, for cases where normalisation is the point), or

```json
{ "ok": false, "code": "manifest.invalid-field", "field": "id",
  "errors": [ { "code": "manifest.invalid-field", "field": "id" } ] }
```

`errors` is the complete set of errors a conforming implementation reports in
one pass, compared as a set of `(code, field)` pairs; order is not part of the
contract. `code` and `field` repeat the first error the Dart host reports.
`field` is a path (`permissions.network[1]`, `settings[0].options[2].value`,
`author.name`) and is absent when the error has no field. Parse-level errors
(`manifest.malformed`, `manifest.invalid-encoding`) have no field;
`manifest.duplicate-key` names the repeated key. Structural errors (missing or
wrongly typed members) stop the permission and settings rules, so a case that
combines them lists only what is reported. Error values and messages are not
part of the contract.

`apiCompatibility` cases are `{ name, description, host, declared, expected }`
with `host` and `declared` as `major.minor` strings and `expected` either
`{ "ok": true }` or `{ "ok": false, "code": "package.api-too-new" |
"package.api-unsupported" }`. A plugin is compatible when its major equals the
host major and its minor is at most the host minor; a higher major or minor is
`package.api-too-new`; a lower major is `package.api-unsupported`. Numbers
compare numerically (`1.10` is above `1.9`).

The `secret` setting type of plugin API 1.1 (`add-librivox-debrid`) is covered
by the `secret-setting-*` cases of `cases`: accepted on `apiVersion` 1.1 or
later with the default `""`, refused with `manifest.invalid-setting` for a
default other than `""` (`settings[i].default`), and for API 1.0
(`settings[i].type`). Both the app and the SDK run them.

Not pinned, because implementations may differ: integer-valued numbers
written with a fraction or exponent (`1.0`, `1e2`) as setting defaults, and
integers beyond the language's native range. Do not rely on them.

## allowlist.json

```
{ format, note, limits{maxPatterns}, patternCases[...], listCases[...], matchCases[...] }
```

All entries are `permissions.network` entries (the grammar also governs
`permissions.signIn`, minus wildcards). Error code of every rejection is
`manifest.invalid-permission`.

`patternCases`: `{ name, description, pattern, expected }`, one entry parsed on
its own. `expected` is `{ "ok": true, "canonical": "*.example.org",
"wildcard": true }` (canonical form: ASCII lowercase, one trailing dot
removed, Unicode labels as `xn--` A-labels, `*.` kept; the canonical form is
itself a valid pattern that canonicalises to itself) or `{ "ok": false,
"code": "manifest.invalid-permission", "problem": "ip-literal" }`. `problem`
is one of `empty`, `not-host-name`, `ip-literal`, `local-name`,
`single-label`, `public-suffix`, `wildcard-on-public-suffix`, `bad-wildcard`,
`invalid-host-name`, `duplicate`. Acceptance is the contract; the problem name
is the host's diagnosis and a different but defensible name is not a
disagreement, though matching it is preferred.

`*` alone (any public website) needs plugin API 1.3, so it is a
`bad-wildcard` in `patternCases`, which name no version, and in every list
that is not a plugin manifest's.

`listCases`: `{ name, description, apiVersion?, patterns, expected }`, a whole list as it
appears in a manifest: `{ "ok": true, "canonical": [...] }` or `{ "ok": false,
"errors": [ { "code", "field": "permissions.network[2]", "problem" } ] }`. A
list-level error (more than 64 entries) has the field `permissions.network` and
the problem `too-many`. Every bad entry is reported in one pass; an entry equal
to an earlier one after normalisation is `duplicate`. `apiVersion` is the
manifest's: `*` is accepted from `1.3` on and is `any-host-needs-newer-api`
below.

`matchCases`: `{ name, description, apiVersion?, patterns, host | url, expected }` with
`expected: { "allowed": true | false }`; `patterns` are valid entries.
`host` cases ask whether a bare host name (any case, Unicode or A-labels, one
optional trailing dot) is allowed; anything that is not a host name is refused.
`url` cases ask whether a URL string may be fetched: scheme `https` only, an
authority, no userinfo, port absent or 443 (any spelling of it), the host
percent-decoded once and then handled like a `host` case. URL text containing a
backslash, whitespace or a control character is refused before parsing,
because URL parsers disagree about it. IP literals in any spelling never
match, whatever the list. A wildcard covers exactly one more label, never the
apex nor deeper names; a public suffix is never matched by a named entry.
`*` covers a host of at least two labels whose last label is not a special-use
or local-only name and not `test`; everything else about the host and the URL
stays as above.

The IDN subset is part of the contract: only lowercase letters, other
letters, modifiers, marks and digits are accepted in non-ASCII labels, and
anything UTS #46 would map (uppercase non-ASCII, fullwidth forms, the
ideographic full stop, U+00DF, joiners) is refused rather than mapped.

## package.json

```
{ format, note, fixtureBase, keyring, limits{...}, coverageExceptions{...}, cases[...] }
```

The pipeline under test is the installer's: read the archive (layout, names,
sizes, compression), then verify it (strict manifest, hash declarations,
manifest rules, signature against `keyring`, bundle and icon hashes). The
first failing stage decides the code.

A case is `{ name, description, archive, expected }`. `archive` is one of

- `{ "fixture": "corpus/zip-slip-dotdot.golpo" }`: an existing file of the
  generated fixture set, resolved against `fixtureBase` (a path relative to the
  repository root; `packages/golpo_plugin_host/test/fixtures/packages`).
  `keyring` (relative to the same directory) is the keyring to verify with:
  test keys, TEST ONLY, one first-party and one pinned unverified. Every file
  listed in `good.json` and `corpus.json` of that directory appears as a case
  named `fixture-<file name>`.
- `{ "entries": [ { "name", "content", "method", "kind" } ] }`: an archive to
  build, with entries in this order. `name` is the entry name exactly as
  written (an empty string and `\u0000` are meant literally), `content` a
  content object, `method` `"deflate"` (default) or `"stored"`, `kind` `"file"`
  (default), `"symlink"` (Unix mode in the external attributes; the content is
  the link target), `"directory"` or `"fifo"`. Build a plain zip: version needed
  20, no data descriptors, no extra fields, no comments, local and central
  headers identical, CRC-32 of the content, sizes of the stored or deflated
  data, Unix regular-file mode for `"file"`. Archive-level corruption
  (truncation, trailing bytes, header mismatches, encryption, zip64) is not
  expressible this way and is covered by fixtures.

`expected` is `{ "ok": true, "trust": "unsigned" }` (trust is one of
`first-party`, `publisher-signed-pinned`, `publisher-signed-unknown`,
`unsigned`) or `{ "ok": false, "code": "package.unsafe-path" }`. Only the code
of the first error is pinned. Rejection leaves nothing behind in staging.

Error codes (`package_error.dart`) that no case can raise are listed with the
reason in `coverageExceptions`: `package.bundle-other-host`,
`package.unpacked-disabled` and `package.signature-unavailable` belong to the
unpacked form, which has no archive; `package.api-too-new` and
`package.api-unsupported` are decided by the API compatibility check
(`manifest.json`, `apiCompatibility`), not by reading an archive.

## canonical.json

```
{ format, note, limits{maxManifestBytes, maxManifestDepth, maxSafeInteger}, cases[...], manifestCases[...] }
```

The pipeline under test: read the bytes with the strict reader of `manifest.json` (same rules and
codes, but any top-level value), then serialise the value in the RFC 8785 (JCS) canonical form as
UTF-8. That is the byte string publisher signatures cover (task REF-108).

`cases`: `{ name, description, input, expected }`, `input` a content object, `expected` either
`{ "ok": true, "canonical": "<canonical text>", "sha256": "<hex of its UTF-8>" }` or
`{ "ok": false, "code": "manifest.duplicate-key", "field": "a" }` (`field` as in `manifest.json`).
The inputs and expectations are written by hand from RFC 8785 (sections 3.2.2 to 3.2.4, the
number table of appendix B) and the strict reader's rules; the generator runs each through the
host and refuses to write the file if the host disagrees.

`manifestCases`: one per case of `manifest.json`, same name, `expected` either
`{ "ok": true, "sha256": "<hex SHA-256 of the canonical bytes>" }` or the strict-read error as
above. Unlike the rest of this directory these values are computed by the host, which is the
reference for the signed bytes; they let another implementation prove byte equality on the whole
manifest corpus. Build the input bytes as `manifest.json` describes.

One deliberate difference from RFC 8785: integer literals (no fraction or exponent) beyond 2^53-1
are refused by the strict reader (I-JSON), so `9007199254740992` is rejected while
`9007199254740992.0` reads and canonicalises to `9007199254740992`.
## fetch-safety.json

```
{ format, note, limits{...}, world{...}, urlCases[...], equivalentUrlCases[...],
  addressCases[...], redirectCases[...], redirectChainCases[...],
  headerCases[...], methodCases[...], userAgentCases[...] }
```

The rules of `host.fetch` (plugin-host-api spec: "Allowlisted fetch",
"Plugin-set User-Agent", "Fetch redirect and address safety", "Fetch limits
and isolation"; design D5). The pipeline under test is a plugin calling
`host.fetch(url, { method, headers, body })` against a fake resolver and
HTTPS servers for every name in the file: nothing touches the real network.

**Encoding.** Every value is text and the file is pure ASCII: control
characters, NUL, DEL, U+2028 and every non-ASCII character are written as
JSON `\uXXXX` escapes (UTF-16 code units), so a look-alike letter is visible
and no tool can alter it. No case needs bytes JSON cannot carry; raw-byte
inputs (a non-UTF-8 `Location`) stay in the Dart test. A future case that
needs them uses a content object (above) in a member whose name says so.

**Outcomes.** A refusal is `{ "ok": false, "code": "network",
"reason": "domain-not-allowed" }`: the `code` and `reason` of the error
plugin code sees (`plugin-fault`/`invalid-request` for a malformed request).
Messages are not part of the contract. Success is `{ "ok": true }` plus the
section's result.

**`limits`** are the host's, named as in `policy.dart` and the SDK's `policy/limits.json`: `fetchMaxRedirects` 5,
`fetchMaxResolvedAddresses` 16, `fetchMaxRequestHeaders` 64, `fetchMaxRequestHeaderBytes`
32768 (names plus values), `fetchMaxUrlLength` 8192 (UTF-16 code units),
`fetchMaxUserAgentChars` 256. A test fails if the host changes them.

**`world`** is the fixed setting:

- `allowlist`: the plugin's `permissions.network`, for every section except
  the two URL sections, which use `urlAllowlist`.
- `publicAddress`: what every name resolves to unless a case says otherwise.
- `appVersion`, `pluginId`: the app and the plugin; `defaultUserAgent` is
  `Golpo/<appVersion> (plugin <pluginId>)`.
- `addressUrl`, `redirectUrl`, `headerRequest` (`url`, `method`, `body`),
  `methodUrl`, `userAgentUrl`: the request each section makes.

Every case is `{ name, description, ..., expected }`; names are unique per
section and stable (they are the test's names).

- `urlCases`: `{ url, expected }`, a first URL that is refused before any DNS
  question or connection (`domain-not-allowed`, or `insecure-scheme` for
  another scheme or a relative URL).
- `equivalentUrlCases`: `{ url, expected: { ok, host } }`, another spelling
  of an allowed URL: exactly `host` is resolved, sent as SNI and as `Host`,
  and nothing else is reached.
- `addressCases`: `{ addresses, expected }`, the DNS answer (address texts,
  in order; empty means no address) for the host of `addressUrl`, which is
  then fetched. Refused: no connection is made. `ok`: the first address is
  connected. Every address of an answer is vetted, also those past
  `fetchMaxResolvedAddresses`; an empty answer is `dns-failed`.
- `redirectCases`: `{ location, expected, reaches }`, the `Location` of a 302
  answered by `redirectUrl`. Nothing but the host of `redirectUrl` and
  `reaches` (a host or `null`) is resolved or requested.
- `redirectChainCases`: `{ request, server, expected, received }`. `request`
  is `{ url, method?, headers?, body? }`. `server` scripts URLs:
  `{ url, status, location }` redirects, `{ url, status, body }` answers;
  anything else answers 404. `received` is the complete, ordered list of
  requests the servers must see: `{ url, method, body?, headers? }`, where
  `headers` maps lowercase names to the value that must arrive or `null` for
  "absent" (other headers are not checked) and a missing `body` is not
  checked. On success the response is the last hop's `status` and `body`.
- `headerCases`: `{ headers, expected }`, plugin headers on `headerRequest`.
  Refused: before any DNS question. Otherwise `expected` is `{ ok, header,
  received: "sent" | "stripped" }`: `sent` means `header` arrives with the
  given value trimmed, `stripped` that it does not arrive with the given
  value (it may carry the host's own) and no `Proxy-*` header arrives. In
  both, the server gets one request with the host's framing
  (`Content-Length` of the body, no `Transfer-Encoding`,
  `Accept-Encoding: gzip`) and no injected header.
- `methodCases`: `{ method, expected }`, refused or `{ ok, received }`, the
  method the server sees.
- `userAgentCases`: `{ userAgent, expected: { ok, received } }`, a plugin
  `User-Agent` (`null`: none set); `received` is `sent` (unchanged) or
  `default` (`world.defaultUserAgent`).

## host-services.json

```
{ format, note, limits{...}, world{pluginId, otherPluginId},
  grantCases[...], storageCases[...], secureStorageCases[...], settingsCases[...],
  cryptoCases[...] }
```

What the host object of a plugin is, and what its storage and settings
services answer (plugin-host-api spec: "Host API surface and versioning",
"Private key-value storage", "Private secure storage", "Settings and logging
services", "Cryptographic helpers"; `packages/golpo_plugin_host/doc/host-api-v1.md`
sections 3.1, 3.5, 3.7, 3.8 and 3.10). Pure ASCII like `fetch-safety.json`, but escaped before UTF-8
encoding, so lone surrogates survive as `\uXXXX` escapes.

**`limits`**, named as in `policy.dart`: `pluginStorageQuotaBytes`,
`storageEntryOverheadBytes`, `maxStorageKeyChars`, `maxStorageEntries`,
`maxPluginValueDepth`, `maxSecureStorageEntries`,
`maxSecureStorageValueBytes`, `maxSecureStorageKeyChars`,
`secureStorageLockedRetryAfterSeconds`, `maxCryptoRandomBytes`,
`maxCryptoHashInputBytes`.

- `grantCases`: `{ manifest: { apiVersion, capabilities, network,
  secureStorage }, expected }`. `expected` is `{ ok: true, apiVersion,
  members }`, every granted member name in the host's table order
  (`apiVersion`, `PluginError`, `log.debug`, ..., `settings.all`), or
  `{ ok: false }` when the host refuses the declared API.
- `storageCases`, `secureStorageCases`: `{ steps }`, run in order against
  fresh, empty stores for `world.pluginId` and `world.otherPluginId`
  (secure storage granted to both).
- `settingsCases`: `{ settings, stored, steps }`: `settings` is the
  manifest's `settings` declaration of `world.pluginId`, `stored` the user's
  stored values (any JSON value, also for undeclared keys).
- `cryptoCases`: `{ steps }` for `crypto.randomBytes` and `crypto.sha256`
  (no state: each step stands alone). SHA-256 answers are published known
  answers (FIPS 180-4, RFC 7636 appendix B) or digests computed with
  `shasum -a 256`, never by the code under test, and are given as the
  standard base64 text the host answers with.

A step is one of:

- `{ call, args | argsJson, plugin?, expected }`: a host request for member
  `call` by `world.pluginId` (or `world.otherPluginId` when `plugin` is
  `"other"`). `args` is the argument array as a JSON value; `argsJson` is the
  exact JSON text the sandbox sends, used where number text matters (it is
  text the sandbox can write: Number::toString of a double). An object
  `{ "$repeat": unit, "count": n }` anywhere in `args` stands for the string
  of `n` copies of `unit` (**repeated strings**). `expected` is
  `{ ok: true, result }` (the result after a JSON round trip; for an object
  the member order is part of the result), `{ ok: true, length }` (an array
  of that length), `{ ok: true, byteLength }` (canonical standard base64
  text of that many bytes: random bytes, whose value is not fixed) or
  `{ ok: false, code, reason, retryAfterSeconds? }`.
- `{ usedBytes, plugin? }`: the bytes the plugin's storage counts toward its
  quota now.
- `{ fill: { member, keyPrefix, count, value } }`: `count` calls of `member`
  with `[keyPrefix + i, value]` for `i` from 0, each must succeed.
- `{ secureStore: "available" | "locked" | "unavailable" }`: the device's
  secure store from now on.

## sandbox-results.json

```
{ format, note, limits{maxPluginValueBytes, maxPluginValueDepth, maxPluginValueItems},
  sandbox{memoryBytes, stackBytes, cpuBudgetMs}, apiVersion,
  globalSurface{ownKeys[...], forbidden[...]}, cases[...] }
```

Task REF-111. Written by hand in `lib/vectors_sandbox.dart` from
`packages/golpo_plugin_host/native/golpo_qjs.h`; the app's native shim and the
plugin SDK's harness engine (the same C sources compiled to WebAssembly) must
both give exactly the expected outcome.

- `globalSurface.ownKeys`: the sorted `Reflect.ownKeys(globalThis).map(String)`
  of a fresh sandbox with no `host` installed, without
  `Symbol(Symbol.toStringTag)`. `forbidden`: names that must be `undefined`
  however they are reached. The native shim test reads both lists from the
  generator, so they exist once.
- A case is `{ name, description, script, argsJson?, expected }`. Run it in a
  fresh sandbox with the `sandbox` limits; install `host` with no members and
  `apiVersion`; evaluate `script` as a strict classic script named
  `bundle.js` (it must give `OK` or `E_REJECTED`; the completion value is
  ignored); call the global function `result` with `argsJson` (default `[]`);
  while the outcome is `PENDING`, run pending jobs (a non-`OK` outcome of
  that is the result), poll, and stop when no job ran.
- `expected.code` names the status (`OK`, `PENDING`, `E_EXCEPTION`,
  `E_REJECTED`, `E_INVALID_ARGUMENT`, `E_NOT_FOUND`, `E_STACK`, `E_MEMORY`, ...;
  the `GOLPO_QJS_` constants without the prefix). Each other member is
  compared only when present: `json` (the exact JSON text, or `null` for no
  value), `reason` and `detail` (`GOLPO_QJS_REASON_*`, `GOLPO_QJS_DETAIL_*`
  without the prefix), `path`, the thrown `name` and `message`, and `fault`
  (the sandbox's sticky fault afterwards).

## contracts.json

```
{ format, note, limits{...}, context{now, allowlist}, cases[...] }
```

Unlike the other files, the expected verdicts are **computed**: the generator
(`lib/vectors_contracts.dart`) runs the real validators of
`packages/golpo_core/lib/src/plugins/contracts/` over hand-written inputs and
records what they answer, because the contracts are code with many small
decisions, not a table. The inputs are the contract; a changed rule shows as a
diff of this file, which the SDK's validators (`packages/plugin_sdk/src/contracts/`)
must then follow. `limits` are the `ContractLimits` the cases assume, by the names
of `policy/limits.json`.

`context.now` is the host clock (ISO 8601 UTC) and `context.allowlist` the
plugin's `permissions.network` of every case.

A case is `{ name, description, contract, input, options?, expected }`.

- `contract` is one of `search`, `details`, `metadata`, `download`, `account`,
  `sign-in`, `acquire`, `progress-pull`, `progress-push`, `texts`,
  `text-download`, naming the validator (`validateSearchResult`, `validateDetails`,
  `validateMetadataResult`, `validateDownloadDescriptor`, `validateAccountSummary`,
  the gateway's `signIn` rule (nothing or an account summary), `validateAcquireResult`,
  `validateProgressPull`, `validatePushResult`, `validateTextSearchResult`,
  `validateTextDownloadDescriptor`).
- `input` is the JSON the plugin returned. An object `{"$repeat": [text, times]}`
  anywhere in it stands for `text` repeated `times` times (long strings).
- `options` (optional): `expectedId` (details), `pushedCount` (progress-push),
  `requested` (text-download: the format asked for), `coverUrlsMustBeAllowlisted`.
- `expected` is `{ "ok": true, "value": ..., "issues": [...], "omitted": n }` or
  `{ "ok": false, "reason", "path", "faultReason" }`. `value` is the validated
  result as JSON: text cleaned, URLs normalised (host lower-cased, escapes and dot
  segments as Dart's `Uri` writes them, fragment dropped), timestamps as UTC
  ISO 8601 text with milliseconds, defaults filled (`narrators: []`, `chapters: []`),
  optional members absent when not given. `issues` are `{ kind, path, reason, index? }`
  in the order the validator logs them, at most 100 (`omitted` counts the rest).
  `faultReason` is `invalid-output`, `invalid-descriptor` or `unsupported-cipher`.

An implementation passes when its verdict equals `expected` for every case and it
has run every case of the file (the SDK test asserts the count).

## Using the files from another language

1. Read the files; reject unknown `format` values.
2. For each case, build the input exactly as described (content objects,
   archive entries), run the real validation, and compare the verdict as
   described above.
3. Treat an unknown member in a case as a malformed file, so a typo cannot
   silently skip a check.
4. Check that the `limits` and `hostApiVersion` your implementation uses equal
   the headers.
