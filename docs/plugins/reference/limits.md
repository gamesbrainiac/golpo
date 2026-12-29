---
title: Limits, permissions and trust levels
targets: "1.4"
---

# Limits, permissions and trust levels

> This page is generated from `packages/plugin_sdk/policy/limits.json` by `npm run docs:gen:limits`. Do not edit it by hand: change the source and run the command again.

This page lists what the host limits, what a manifest can ask for, and how Golpo trusts a plugin. The limits come from `policy/limits.json`. The permission rules come from the SDK types and the shared test vectors. The trust levels come from the package vectors and a short hand-written section on what the user sees.

## Limits

The host enforces 234 limits on plugins and on what it exchanges with them. Each is named as in `policy/limits.json`, the file that the app and this SDK share. Sizes and times are shown in a readable unit, with the exact value in brackets. A count has no unit. The sections below follow the groups of the file.

A limit name is also an anchor: every limit has a heading with that name in lower case. A name that two groups share, such as `idMaxLength`, carries its group in the heading.

| Area | Limits | What it bounds |
| --- | --- | --- |
| [Sandbox and values](#sandbox-and-values) | 15 | The size of one plugin runtime and of what crosses the sandbox boundary, in either direction. |
| [Time, queueing and faults](#time-queueing-and-faults) | 17 | How long a plugin may compute and wait, how many of its calls may queue, and when repeated faults suspend it. |
| [Network requests](#network-requests) | 16 | What one `host.fetch` may send, receive and wait for. |
| [Cookies](#cookies) | 14 | The per-plugin cookie jar, which `host.fetch` and the sign-in sheet fill. |
| [Storage](#storage) | 4 | The private key-value store `host.storage`. |
| [Secure storage](#secure-storage) | 4 | The private store in the platform keychain, `host.secureStorage`. |
| [Crypto](#crypto) | 2 | Secure random bytes and SHA-256, `host.crypto`. |
| [Logs, redaction and plugin errors](#logs-redaction-and-plugin-errors) | 46 | The per-plugin structured log, the redaction of secrets from it, and the errors a plugin reports. |
| [Package and archive](#package-and-archive) | 13 | The plugin archive (`.golpo`) and its unpacked form. |
| [Manifest](#manifest) | 17 | The size and shape of `manifest.json`, and the lengths of its fields. |
| [Results and descriptors](#results-and-descriptors) | 41 | The bounds the host applies to everything a plugin returns: search pages, details, progress, download descriptors and text descriptors. |
| [Icon](#icon) | 1 | The optional plugin icon. |
| [Calls the app makes to a plugin](#calls-the-app-makes-to-a-plugin) | 15 | The bounds on what the app sends to your entry points and how it backs off. |
| [Spend confirmation](#spend-confirmation) | 2 | The one-shot confirmation that authorises an `acquire` call that may spend credit. |
| [Credit ledger](#credit-ledger) | 2 | The balance monitoring around `acquire`. |
| [Sign-in](#sign-in) | 5 | `host.auth.openSignIn` and its sheet. |
| [Installer, trust and revocation](#installer-trust-and-revocation) | 20 | The bounds the app applies while it installs, pins keys and checks revocation. |

### Sandbox and values

The size of one plugin runtime and of what crosses the sandbox boundary, in either direction.

#### `maxPluginValueBytes`

Value: 2 MiB (2097152 bytes). Largest serialised value, as JSON, that crosses the sandbox boundary in either direction: an argument, a result or a host answer. A larger value is refused.

#### `maxPluginValueDepth`

Value: 32. Deepest nesting of arrays and objects in such a value.

#### `maxPluginValueItems`

Value: 5000. Most array items in such a value, summed over the whole value. Object properties do not count: the byte limit bounds them.

#### `pluginHeapLimitBytes`

Value: 64 MiB (67108864 bytes). Heap of one plugin runtime. A plugin that needs more is stopped.

#### `pluginStackLimitBytes`

Value: 512 KiB (524288 bytes). JavaScript stack of one plugin runtime.

#### `maxHostCallsInFlight`

Value: 64. Most host requests one call may have outstanding: sent and not yet answered. Beyond it the promise is rejected with reason `host-call-limit`. Await every host request: when the entry point returns, requests without an answer are cancelled, and some may never have started.

#### `pluginMaxJobsPerRun`

Value: 1048576. Most pending promise jobs the sandbox runs in one turn.

#### `maxWorkerErrorChars`

Value: 8192 characters. Longest diagnostic text an error message from the sandbox may carry.

#### `maxHostMemberChars`

Value: 64 characters. Longest name of a member of `host`.

#### `maxHostMembers`

Value: 32. Most members of `host`, log members and async members together, that the sandbox can install.

#### `maxAsyncHostMembers`

Value: 28. Most async host members one plugin may be granted: the member limit less the 4 log members that every plugin has.

#### `maxEntryPointNameChars`

Value: 64 characters. Longest entry point name in an error message from the sandbox.

#### `maxPluginErrorNameChars`

Value: 256 characters. Longest error name the host accepts from a thrown plugin error.

#### `maxPluginErrorCodeChars`

Value: 64 characters. Longest error `code` or `reason` the host accepts from a plugin, or sends in a host error.

#### `maxHostErrorMessageChars`

Value: 1000 characters. Longest message of a host error returned to the plugin. A longer message is cut.

### Time, queueing and faults

How long a plugin may compute and wait, how many of its calls may queue, and when repeated faults suspend it.

#### `pluginCpuBudgetMs`

Value: 2 seconds (2000 ms). Interpreter time of one entry-point call. The same budget applies to the top-level code of the bundle at load.

#### `pluginWorkerExitGraceMs`

Value: 2 seconds (2000 ms). How long a worker asked to dispose of its runtime may take to exit before it is killed.

#### `pluginCallDeadlineMs`

Value: 30 seconds (30000 ms). Wall-clock deadline of one entry-point call, host waits included. An entry point with its own deadline (see [`pluginCallDeadlinesMs`](#plugincalldeadlinesms)) uses that instead.

#### `pluginCallDeadlinesMs`

Value: `acquire` 2 minutes (120000 ms), `getDownload` 2 minutes (120000 ms), `signIn` 2 minutes (120000 ms). Wall-clock deadlines of the entry points that differ from [`pluginCallDeadlineMs`](#plugincalldeadlinems), by entry point name.

#### `pluginLoadDeadlineMs`

Value: 10 seconds (10000 ms). Wall-clock deadline of loading a plugin: reading the bundle, running its top-level code and checking its entry points.

#### `pluginCancelGraceMs`

Value: 2 seconds (2000 ms). How long the worker may take to confirm a cancel before it is abandoned.

#### `pluginAbandonedWorkerKillDelayMs`

Value: 10 seconds (10000 ms). How long an abandoned worker may keep running before it is killed.

#### `pluginMaxAbandonedWorkers`

Value: 2. Most abandoned workers of one plugin that may still be running when a new load starts. A load beyond it fails with `plugin-fault` reason `runtime-error`.

#### `pluginMaxQueuedCalls`

Value: 4. Most calls of one plugin that may wait while another of its calls runs. The next call fails with `rate-limited`.

#### `pluginQueueRetryAfterSeconds`

Value: 1 second. The `retryAfterSeconds` of a `rate-limited` refusal made by the queue.

#### `pluginQueueWaitLimitMs`

Value: 1 minute (60000 ms). Longest a call may wait in its plugin's queue before it starts. It then fails with `rate-limited` reason `queue-wait`.

#### `pluginUserWaitCapMs`

Value: 15 minutes (900000 ms). Longest a call's deadline may stay paused while host-owned sheets wait for the user, counted over all its sheets together. At the cap the sheets close and the call is cancelled.

#### `pluginFaultSuspendThreshold`

Value: 5. Faults within the fault window that suspend a plugin.

#### `pluginFaultWindowMs`

Value: 10 minutes (600000 ms). The sliding window faults are counted in.

#### `pluginIdleUnloadAfterMs`

Value: 5 minutes (300000 ms). How long a loaded runtime may stay idle before it is unloaded. The next call reloads it: storage persists, in-memory globals do not.

#### `pluginMaxLoadedRuntimes`

Value: 6. Most plugin runtimes loaded at once. A plugin that needs a slot evicts the least recently used idle runtime, or waits in its queue.

#### `pluginPlacePatienceMs`

Value: 3 seconds (3000 ms). How long a plugin may wait for one of the [`pluginMaxLoadedRuntimes`](#pluginmaxloadedruntimes) places when all of them are busy. Then the call that has run longest, and at least this long, is stopped to make room. It ends with `rate-limited` reason `slot-needed`, the plugin's log says so, and it is not a fault. A spend, a sign-in, a sign-out and a call that opened the sign-in sheet are never stopped.

### Network requests

What one `host.fetch` may send, receive and wait for. The host applies these to every redirect hop too.

#### `fetchMaxResponseBytes`

Value: 10 MiB (10485760 bytes). Largest response body of one fetch, counted after decompression. A larger body fails with `network` reason `response-too-large`. The body also crosses the sandbox boundary, so the smaller limit [`maxPluginValueBytes`](#maxpluginvaluebytes) applies to it first.

#### `fetchMaxRedirects`

Value: 5. Most redirects one fetch follows. The next one fails with `network` reason `too-many-redirects`.

#### `fetchDnsTimeoutMs`

Value: 10 seconds (10000 ms). Longest DNS lookup of one hop.

#### `fetchConnectTimeoutMs`

Value: 10 seconds (10000 ms). Longest TCP connect plus TLS handshake of one hop.

#### `fetchResponseHeadTimeoutMs`

Value: 10 seconds (10000 ms). Longest wait from sending a request until the whole response head has arrived.

#### `fetchIdleTimeoutMs`

Value: 10 seconds (10000 ms). Longest gap between two chunks of the body before the response is aborted with `network` reason `timeout`.

#### `fetchDeadlineMs`

Value: 20 seconds (20000 ms). Overall deadline of one fetch: redirects, queueing behind the concurrency limit and the body included. Expiry fails with `network` reason `timeout`.

#### `fetchMaxConcurrent`

Value: 6. Most fetches of one plugin in flight at once. Further requests wait for a free slot.

#### `fetchMaxUrlLength`

Value: 8192 characters. Longest URL of a request or a redirect target.

#### `fetchMaxRequestHeaders`

Value: 64. Most request headers one request may carry.

#### `fetchMaxRequestHeaderBytes`

Value: 32 KiB (32768 bytes). Largest total size of the request headers, names plus values.

#### `fetchMaxResponseHeaderBytes`

Value: 64 KiB (65536 bytes). Largest response head accepted, names plus values of all headers. A larger head fails with `network` reason `response-too-large`.

#### `fetchMaxGzipHeaderBytes`

Value: 16 KiB (16384 bytes). Largest gzip member header of a `Content-Encoding: gzip` body. A longer header fails with `network` reason `protocol-error`.

#### `fetchMaxResolvedAddresses`

Value: 16. Most addresses of one DNS answer that are tried when connecting. Every address is checked, and one that is not public fails the request.

#### `fetchMaxUserAgentChars`

Value: 256 characters. Longest `User-Agent` a plugin may set, in printable ASCII characters.

#### `fetchGzipInputSliceBytes`

Value: 4 KiB (4096 bytes). Input fed to the gzip decoder at a time, so that the response size budget is checked after each slice.

### Cookies

The per-plugin cookie jar, which `host.fetch` and the sign-in sheet fill. The jar follows RFC 6265bis where it sets a number.

#### `cookieMaxNameValueBytes`

Value: 4 KiB (4096 bytes). Largest `name=value` of one cookie. A longer `Set-Cookie` is ignored.

#### `cookieMaxAttributeValueBytes`

Value: 1 KiB (1024 bytes). Longest cookie attribute value. A longer attribute is ignored and the cookie is kept without it.

#### `cookieMaxAttributes`

Value: 32. Most attributes of one `Set-Cookie` that are read. Later ones are ignored.

#### `cookieMaxPerResponse`

Value: 50. Most `Set-Cookie` headers of one response that are read.

#### `cookieMaxPerHost`

Value: 50. Most cookies the jar of one plugin keeps for one host or `Domain`.

#### `cookieMaxPerPlugin`

Value: 200. Most cookies the jar of one plugin keeps.

#### `cookieMaxBytesPerPlugin`

Value: 262144. Most bytes the jar of one plugin keeps: name, value, domain and path of every cookie plus the per-cookie overhead.

#### `cookieEntryOverheadBytes`

Value: 64 bytes. Bytes counted for each cookie on top of its text.

#### `cookieMaxLifetimeMs`

Value: 400 days (34560000000 ms). Longest a cookie with `Expires` or `Max-Age` is kept. A later expiry is cut to it.

#### `cookieSessionLifetimeMs`

Value: 30 days (2592000000 ms). How long a session cookie, one with no `Expires` and no `Max-Age`, is kept after it was set. Session cookies survive an app restart for this long.

#### `cookieMaxHeaderBytes`

Value: 16 KiB (16384 bytes). Most bytes of the `Cookie` header the jar adds to one request. Cookies beyond it are left out.

#### `cookieLastAccessGranularityMs`

Value: 1 hour (3600000 ms). A cookie's last-use time is written back at most this often.

#### `cookieSetCookieSlackBytes`

Value: 16 KiB (16384 bytes). Bytes of attributes allowed beyond the name and value limit in one `Set-Cookie` header before it is ignored unparsed.

#### `cookieMaxAgeClampSeconds`

Value: 1099511627776 seconds. `Max-Age` and similar second counts are clamped to plus or minus this many seconds before date arithmetic.

### Storage

The private key-value store `host.storage`.

#### `pluginStorageQuotaBytes`

Value: 1 MiB (1048576 bytes). Most bytes one plugin may keep. An entry counts its key, its value as compact JSON and the per-entry overhead. Replacing a value counts only the difference.

#### `storageEntryOverheadBytes`

Value: 64 bytes. The fixed cost added to every entry, so that many tiny entries cannot dodge the quota.

#### `maxStorageKeyChars`

Value: 256 characters. Longest key, in UTF-16 code units, which is what JavaScript's `key.length` counts.

#### `maxStorageEntries`

Value: 1000. Most entries one plugin may store. This also bounds what `keys()` returns. A new key beyond it fails with `storage-quota`.

### Secure storage

The private store in the platform keychain, `host.secureStorage`. It exists only with `permissions.secureStorage: true`.

#### `maxSecureStorageEntries`

Value: 32. Most entries one plugin may keep. Overwriting a key does not add an entry.

#### `maxSecureStorageValueBytes`

Value: 8 KiB (8192 bytes). Largest value, measured as the UTF-8 length of the string.

#### `maxSecureStorageKeyChars`

Value: 64 characters. Longest key.

#### `secureStorageLockedRetryAfterSeconds`

Value: 1 minute (60 seconds). The `retryAfterSeconds` of the `rate-limited` refusal a call gets while the device keeps the keychain locked, for example before the first unlock after a restart.

### Crypto

Secure random bytes and SHA-256, `host.crypto`. Every plugin has it, with no permission.

#### `maxCryptoRandomBytes`

Value: 1 KiB (1024 bytes). Most bytes one `host.crypto.randomBytes` call returns. A length from 1 to it is accepted; any other length is refused with `invalid-argument`.

#### `maxCryptoHashInputBytes`

Value: 64 KiB (65536 bytes). Largest input of one `host.crypto.sha256` call: the UTF-8 bytes of a string, or the decoded bytes of `{ base64 }`. A larger input is refused with `invalid-argument` before it is hashed.

### Logs, redaction and plugin errors

The per-plugin structured log, the redaction of secrets from it, and the errors a plugin reports. The redaction limits keep redaction fast and bounded: you meet them only with very large secrets.

#### `maxLogMessageChars`

Value: 2000 characters. Longest log message delivered to the log. A longer message is cut and ends in an ellipsis.

#### `maxLogFieldsChars`

Value: 4000 characters. Longest JSON text of the `fields` object of a log entry. A larger object is dropped from the entry.

#### `maxLogEntriesPerCall`

Value: 200. Most log entries delivered per call and per bundle load. Further entries are dropped and counted, and one host notice reports the count.

#### `maxLogEntriesPerPlugin`

Value: 1000. Most entries the log keeps per plugin. Older ones are evicted.

#### `maxLogBytesPerPlugin`

Value: 524288. Most stored bytes of log entries per plugin: message plus fields JSON plus the per-row overhead. Older entries are evicted.

#### `logRowOverheadBytes`

Value: 64 bytes. The fixed cost added to the size of every stored log entry.

#### `maxBufferedLogEntries`

Value: 500. Most log entries held in memory while waiting for the next write. A flood beyond it drops the oldest and records a host notice with the count.

#### `logFlushBatchEntries`

Value: 100. How many buffered entries make the log write without waiting for the flush delay.

#### `logFlushDelayMs`

Value: 250 ms. How long the log waits after the first buffered entry before it writes the buffer.

#### `maxRequestLogEntriesPerPlugin`

Value: 500. Most request entries the log keeps per plugin, apart from the entries of the plugin itself. Older ones are evicted.

#### `maxRequestLogBytesPerPlugin`

Value: 524288. Most stored bytes of request entries per plugin, counted like [`maxLogBytesPerPlugin`](#maxlogbytesperplugin) and apart from it.

#### `maxRequestLogAddressChars`

Value: 1000 characters. Longest address a request entry shows. The whole address is redacted before it is cut.

#### `maxRequestLogDetailChars`

Value: 300 characters. Longest explanation of a failure in a request entry.

#### `maxRequestLogWordChars`

Value: 100 characters. Longest short text of a request entry, such as the method or the content type.

#### `maxRequestLogParamNames`

Value: 20. Most parameter names an entry for an audiobook or text file lists. Parameter values are never shown.

#### `maxRequestLogParamNameChars`

Value: 32 characters. Longest parameter name such an entry shows. A longer one is only counted, because it may itself be a key.

#### `requestLogParamNameDigits`

Value: 4. A parameter name with this many digits is only counted, because it may itself be a key.

#### `requestLogDetailDurationMs`

Value: 1 day (86400000 ms). How long the detailed request log stays on after the user turned it on.

#### `maxRequestLogBodyChars`

Value: 2000 characters. Longest beginning of a text body a detailed request entry shows.

#### `requestLogBodyWindowChars`

Value: 8000 characters. The beginning of an answer in which secrets are hidden before it is cut to [`maxRequestLogBodyChars`](#maxrequestlogbodychars).

#### `requestLogBodyWindowBytes`

Value: 32000 bytes. The bytes of an answer that are kept in memory for [`requestLogBodyWindowChars`](#requestlogbodywindowchars).

#### `maxRequestLogRequestBodyBytes`

Value: 32 KiB (32768 bytes). Largest request body that is checked for secrets. With a larger one a detailed entry shows no body.

#### `maxRequestLogHeaders`

Value: 40. Most headers a detailed request entry shows each way.

#### `maxRequestLogFieldsChars`

Value: 32768 characters. Longest fields JSON of a request entry. One over it loses its bodies, then its headers.

#### `logQueryDefaultLimit`

Value: 100. Default number of entries a log query returns.

#### `maxPluginErrorMessageChars`

Value: 200 characters. Longest message of an error a plugin reports. The host cuts it and never treats it as markup.

#### `maxPluginRetryAfterSeconds`

Value: 1 hour (3600 seconds). Largest `retryAfterSeconds` the host honours from a `rate-limited` error of a plugin. A larger value is clamped.

#### `maxPreparingProviderChars`

Value: 40 characters. Longest `preparing.provider` the host keeps from a `rate-limited` answer of `getDownload` (API 1.2), after trimming. A longer one is dropped, not cut.

#### `minRedactedSecretChars`

Value: 6 characters. Shortest registered secret that redaction matches by value. Shorter values would shred ordinary text; the pattern rules still apply to them.

#### `maxRedactedSecretChars`

Value: 4096 characters. Longest registered secret that redaction matches by value.

#### `maxRedactedSecretsPerPlugin`

Value: 128. Most secrets registered per plugin for redaction. Adding another forgets the oldest.

#### `maxRedactionPasses`

Value: 4. Most rewrite passes redaction makes over one string before it replaces the whole string with the redaction marker.

#### `maxRedactionDepth`

Value: 64. Deepest nesting of a log entry's fields that redaction walks. Anything deeper is replaced by the redaction marker.

#### `redactionWorkPerChar`

Value: 400. Work units redaction may spend per UTF-16 code unit of a string, per pass, before it gives up and replaces the string with the redaction marker.

#### `redactionNormalisedNameChars`

Value: 128 characters. Longest parameter or header name kept, from its end, when redaction normalises it for matching.

#### `redactionParamNameScanChars`

Value: 128 characters. Most characters scanned backwards from `=` for a parameter name.

#### `redactionUserinfoScanChars`

Value: 1024 characters. Most characters scanned after `://` for the user info of a URL.

#### `redactionCookieNameMaxChars`

Value: 256 characters. Longest cookie name accepted when redaction reads a `Set-Cookie` line.

#### `redactionCookieExpiresMaxChars`

Value: 40 characters. Longest `Expires` value accepted when redaction reads a `Set-Cookie` line.

#### `redactionCookieMaxAgeMaxDigits`

Value: 12 digits. Most digits of a `Max-Age` value accepted when redaction reads a `Set-Cookie` line.

#### `redactionCookieDomainMaxChars`

Value: 253 characters. Longest `Domain` value accepted when redaction reads a `Set-Cookie` line.

#### `redactionCookiePathMaxChars`

Value: 1024 characters. Longest `Path` value accepted when redaction reads a `Set-Cookie` line.

#### `redactionMaxJsonLeaves`

Value: 32. Most string leaves of a JSON secret that are registered for redaction.

#### `redactionMaxJsonLeafDepth`

Value: 16. Deepest nesting walked when registering the string leaves of a JSON secret.

#### `redactionJsonNameScanChars`

Value: 64 characters. Most characters of a JSON key scanned when redaction looks for quoted names.

#### `redactionJsonSecretFactor`

Value: 16. A secret text longer than this many times the redacted-secret length limit is not parsed as JSON for its string leaves.

### Package and archive

The plugin archive (`.golpo`) and its unpacked form. `golpo-plugin pack` and `golpo-plugin validate` apply the same limits.

#### `maxPackageBytes`

Value: 5 MiB (5242880 bytes). Largest total uncompressed size of a package. It is also the budget of an unpacked package.

#### `maxSignatureBytes`

Value: 16 KiB (16384 bytes). Largest detached `signature` file.

#### `maxArchiveBytes`

Value: 5184 KiB (5308416 bytes). Largest archive file, compressed: the package size plus 64 KiB for zip headers. A larger file is refused before it is parsed, and a package download stops as soon as it passes this size.

#### `packageMaxRedirects`

Value: 5. Most redirects a package download follows. Every hop must be HTTPS and reach a public address; the next redirect refuses the download.

#### `releaseDocumentMaxBytes`

Value: 256 KiB (262144 bytes). Largest release document the host reads when it looks up the latest release of a repository. A larger answer is not read.

#### `updateCheckIntervalSeconds`

Value: 1 day (86400 seconds). Time between two scheduled update checks of one plugin installed from a link. A check the user starts by hand ignores it.

#### `updateValidatorMaxChars`

Value: 256. Longest `ETag` or `Last-Modified` value kept to make the next update check conditional. A longer value is dropped.

#### `maxArchiveEntries`

Value: 16. Most entries an archive may list. A valid package has at most 4: manifest, bundle, icon and signature.

#### `maxEntryNameBytes`

Value: 255 bytes. Longest archive entry name.

#### `maxPackageFileNameLength`

Value: 100 characters. Longest bundle or icon file name a manifest may give for an archive.

#### `archiveHeadBytes`

Value: 512 bytes. Bytes of an entry read to detect its kind by magic bytes.

#### `archiveDiagnosticNameBytes`

Value: 32 bytes. Bytes of an entry name quoted in an unsafe-entry diagnostic.

#### `archiveInflateInputSliceBytes`

Value: 16 KiB (16384 bytes). Input fed to the inflater at a time, so that the size budget is checked after each output chunk.

### Manifest

The size and shape of `manifest.json`, and the lengths of its fields. Lengths count Unicode code points.

#### `maxManifestBytes`

Value: 256 KiB (262144 bytes). Largest manifest file.

#### `maxManifestDepth`

Value: 32. Deepest nesting of arrays and objects in the manifest. The top-level object is depth 1.

#### `maxNetworkPatterns`

Value: 64. Most entries in `permissions.network`.

#### `maxSignInDomains`

Value: 64. Most entries in `permissions.signIn`.

#### `idMinLength`

Value: 3 characters. Shortest plugin `id`.

#### `idMaxLength` (manifest)

Value: 100 characters. Longest plugin `id`.

#### `nameMaxLength`

Value: 40 characters. Longest plugin `name`.

#### `descriptionMaxLength` (manifest)

Value: 300 characters. Longest plugin `description`.

#### `authorNameMaxLength`

Value: 100 characters. Longest `author.name`.

#### `settingLabelMaxLength`

Value: 40 characters. Longest `label` of a setting.

#### `settingKeyMaxLength`

Value: 40 characters. Longest `key` of a setting.

#### `maxSettings`

Value: 30. Most settings a manifest may declare.

#### `maxOptions`

Value: 50. Most options of an enum setting.

#### `optionValueMaxLength`

Value: 100 characters. Longest value of an enum option.

#### `stringDefaultMaxLength`

Value: 500 characters. Longest default value of a string setting.

#### `secretSettingMaxChars`

Value: 1024 characters. Longest value a user may type into a `secret` setting (API 1.1 or later). The host trims it first.

#### `maxSafeInteger` (manifest)

Value: 9007199254740991. Largest integer a manifest may hold. Integers must survive a round trip through JSON doubles (2^53 - 1).

### Results and descriptors

The bounds the host applies to everything a plugin returns: search pages, details, progress, download descriptors and text descriptors. An item beyond a count limit is dropped and reported as an issue; a string beyond a length limit is refused or cut as the entry point reference says. Lengths count Unicode code points after sanitising.

#### `maxSafeInteger` (contracts)

Value: 9007199254740991. Largest integer in a result. Integers must survive a round trip through JSON doubles (2^53 - 1).

#### `maxSearchItems`

Value: 100. Most items kept from one `search` page. Later items are dropped.

#### `maxMetadataCandidates`

Value: 10. Most candidates kept from `lookupMetadata`.

#### `maxProgressEntries`

Value: 1000. Most entries kept from one `pullProgress` result.

#### `maxChapters`

Value: 1000. Most chapters in one details result.

#### `maxPeople`

Value: 20. Most authors, and most narrators, per item.

#### `maxAcquireMethods`

Value: 16. Most acquire methods read from a details result.

#### `maxItemTags`

Value: 3. Most `tags` kept of one item (API 1.4). Further ones are cut.

#### `itemTagMaxLength`

Value: 16 characters. Longest tag of an item. A longer one is dropped, not cut.

#### `idMaxLength` (contracts)

Value: 256 characters. Longest id of an item or a book. Ids are opaque but must be usable as keys.

#### `pageTokenMaxLength`

Value: 512 characters. Longest page token.

#### `titleMaxLength`

Value: 300 characters. Longest title.

#### `personNameMaxLength`

Value: 200 characters. Longest name of an author or a narrator.

#### `descriptionMaxLength` (contracts)

Value: 10000 characters. Longest description.

#### `publisherMaxLength`

Value: 200 characters. Longest publisher name.

#### `seriesNameMaxLength`

Value: 200 characters. Longest series name.

#### `chapterTitleMaxLength`

Value: 300 characters. Longest chapter title.

#### `displayNameMaxLength`

Value: 200 characters. Longest display name in an account summary.

#### `languageMaxLength`

Value: 35 characters. Longest language tag.

#### `rawLengthFactor`

Value: 8. Raw strings longer than this many UTF-16 units per allowed code point are refused without being scanned.

#### `urlMaxLength`

Value: 2048 characters. Longest URL in a result.

#### `maxDurationSeconds`

Value: 365 days (31536000 seconds). Longest duration or position accepted: one year.

#### `maxSeriesPosition`

Value: 100000. Largest series position. Positions are `0` up to this value.

#### `maxCredits`

Value: 1000. Largest credit cost. A `{ credits: n }` availability is `1` up to this value.

#### `minYear`

Value: 1000. Earliest year of a release date or timestamp.

#### `maxYear`

Value: 2999. Latest year of a release date or timestamp.

#### `maxClockSkewMs`

Value: 1 day (86400000 ms). How far an `updatedAt` may be ahead of the host clock. A later one is refused, so a plugin cannot win every latest-wins conflict by lying.

#### `maxReportedIssues`

Value: 100. Issues recorded per result. Further ones are only counted.

#### `timestampMaxLength`

Value: 40 characters. Longest timestamp text, such as `expiresAt` or `updatedAt`, that the host looks at.

#### `maxBase64Chars`

Value: 64 characters. Longest base64 text of a content key, IV or tag that the host looks at. A 32-byte key needs 44 characters.

#### `maxDownloadFiles`

Value: 1000. Most files in one download descriptor. More rejects the descriptor.

#### `maxDownloadBytes`

Value: 64 GiB (68719476736 bytes). Largest `sizeBytes` of one file, and of all files of one descriptor together.

#### `maxDownloadHeaders`

Value: 16. Most request headers one descriptor file may ask the host to send.

#### `downloadHeaderNameMaxLength`

Value: 64 characters. Longest request header name a descriptor file may carry, in ASCII characters.

#### `downloadHeaderValueMaxLength`

Value: 4096 characters. Longest request header value a descriptor file may carry, in ASCII characters.

#### `mimeTypeMaxLength`

Value: 255 characters. Longest `mimeType` of a descriptor file.

#### `descriptorRefreshMarginMs`

Value: 1 minute (60000 ms). A descriptor whose `expiresAt` is this close, or past, must be refreshed with `getDownload` before a transfer starts.

#### `maxTextSearchItems`

Value: 100. Most items kept from one `searchTexts` page. Later ones are dropped.

#### `maxTextFormatEntries`

Value: 16. Most `formats` entries of one text item that are looked at. Later ones are reported as one truncation.

#### `textFormatLabelMaxLength`

Value: 100 characters. Longest `label` of a text format entry.

#### `maxTextDownloadBytes`

Value: 100 MiB (104857600 bytes). Largest `sizeBytes` of a text file.

### Icon

The optional plugin icon.

#### `maxIconBytes`

Value: 256 KiB (262144 bytes). Largest icon file.

### Calls the app makes to a plugin

The bounds on what the app sends to your entry points and how it backs off. They matter to you when you read your arguments or answer `rate-limited`.

#### `maxGatewayQueryChars`

Value: 256 characters. Longest search text, author or narrator the app passes to an entry point.

#### `maxGatewayMetadataTitleChars`

Value: 300 characters. Longest title of a metadata lookup the app sends.

#### `maxGatewayMetadataPersonChars`

Value: 200 characters. Longest author name of a metadata lookup the app sends.

#### `gatewayDefaultBackoffMs`

Value: 1 minute (60000 ms). How long the app keeps an entry point shut after a `rate-limited` answer that gave no `retryAfterSeconds`.

#### `maxAttributedNameChars`

Value: 60 characters. Longest plugin name the app shows when it attributes an error message to the plugin.

#### `progressSyncDefaultBackoffMs`

Value: 1 minute (60000 ms). How long progress sync waits after a `rate-limited` answer to a pull or push that gave no `retryAfterSeconds`.

#### `progressSyncMaxPullRounds`

Value: 20. Rounds of `pullProgress` when the plugin keeps returning full pages.

#### `maxTextDescriptorRefreshAttempts`

Value: 3. Most calls the app makes to `getTextDownload` to get a descriptor that does not need a refresh.

#### `gatewayLoggedIssuePaths`

Value: 5. How many issue paths one log entry about dropped items lists.

#### `maxGatewayLoggedWaits`

Value: 64. How many downloads the app remembers having logged a preparing wait for (a `rate-limited` answer of `getDownload` or `getTextDownload` is logged once per download).

#### `accountMinRefreshIntervalMs`

Value: 1 minute (60000 ms). Shortest interval at which the app asks a plugin again for the account summary.

#### `metadataAutoApplyConfidencePercent`

Value: 80. Confidence, in percent (80 means 0.8), at which the app applies the best `lookupMetadata` candidate to a freshly imported book on its own, filling only empty details.

#### `metadataLengthTolerancePercent`

Value: 2. How far, in percent of the length of the audio, a candidate's `durationSeconds` may be from it for the app to fill narrators, publisher and release date on its own. Of several confident candidates the closest one counts. Without `durationSeconds` the app fills only a missing author and cover and leaves the rest for the user to choose.

#### `enrichmentCoverMaxBytes`

Value: 5 MiB (5242880 bytes). Largest cover image the app downloads from a confident `lookupMetadata` candidate's `coverUrl`; a larger one is not used.

#### `enrichmentCoverTimeoutMs`

Value: 15 seconds (15000 ms). Longest time the app spends downloading that cover; a slower download is abandoned and the book keeps no cover.

### Spend confirmation

The one-shot confirmation that authorises an `acquire` call that may spend credit.

#### `spendConfirmationLifetimeMs`

Value: 1 minute (60000 ms). How long a confirmation stays redeemable after the user's tap. The app redeems it at once; the lifetime only bounds a confirmation kept by mistake.

#### `spendConfirmationTokenBytes`

Value: 16 bytes. Random bytes in a confirmation token.

### Credit ledger

The balance monitoring around `acquire`. A drop in balance that no confirmed spend explains raises an alert and suspends the plugin.

#### `creditLateBillingWindowMs`

Value: 1 hour (3600000 ms). How long a confirmed spend that the balance did not fully show right after its `acquire` may still explain a later drop, for a store that bills late.

#### `maxCreditAlertsPerPlugin`

Value: 20. Most credit alerts kept per plugin. The oldest go first.

### Sign-in

`host.auth.openSignIn` and its sheet. How long a sheet may stay open is [`pluginUserWaitCapMs`](#pluginuserwaitcapms).

#### `signInMaxUrlChars`

Value: 4096 characters. Longest sign-in start URL a plugin may pass.

#### `signInMaxCallbackUrlChars`

Value: 8192 characters. Longest callback URL, with its query and fragment, that the sheet hands back. A longer callback does not complete the sheet.

#### `signInMaxCookieNames`

Value: 16. Most cookie names one `openSignIn` may ask to capture.

#### `signInMaxCookieNameChars`

Value: 256 characters. Longest cookie name a plugin may ask to capture.

#### `signInMaxCapturedCookies`

Value: 64. Most cookies one sign-in returns: one per requested name and sign-in domain.

### Installer, trust and revocation

The bounds the app applies while it installs, pins keys and checks revocation. They concern publishers and the app, not plugin code.

#### `installConsentTimeoutMs`

Value: 15 minutes (900000 ms). How long the installer waits for the consent screen to answer before it treats the install as cancelled.

#### `maxInstallOriginChars`

Value: 2048 characters. Longest install source origin that is stored or shown at consent.

#### `maxInstallPathSegmentChars`

Value: 128 characters. Longest plugin id or version used as a directory name.

#### `removeSignOutGraceMs`

Value: 5 seconds (5000 ms). Extra time, on top of the call deadline, that removing a plugin waits for its remote sign-out.

#### `maxBundledIndexBytes`

Value: 64 KiB (65536 bytes). Largest index file of the bundled plugins that the app parses.

#### `maxBundledPlugins`

Value: 64. Most packages a bundled-plugin index may list.

#### `maxBundledNameChars`

Value: 40 characters. Longest plugin name in a bundled-plugin index.

#### `maxBundledDescriptionChars`

Value: 300 characters. Longest plugin description in a bundled-plugin index.

#### `maxFirstPartyKeysBytes`

Value: 4 KiB (4096 bytes). Largest first-party key file the app accepts.

#### `maxFirstPartyKeys`

Value: 4. Most keys the first-party key file may list.

#### `maxRotationStatementBytes`

Value: 4 KiB (4096 bytes). Largest key-rotation statement file.

#### `maxRotationChainLength`

Value: 8. Most key-rotation statements one package may chain.

#### `maxRotationSequence`

Value: 2147483647. Largest `sequence` of a rotation statement.

#### `maxRetiredKeys`

Value: 64. Most keys a pin remembers as retired. A pin with this many cannot rotate again.

#### `maxRevocationListBytes`

Value: 256 KiB (262144 bytes). Largest revocation list file.

#### `maxRevocationEntries`

Value: 4096. Most entries of all kinds together in a revocation list.

#### `maxRevokedVersionsPerPlugin`

Value: 64. Most versions one plugin entry of a revocation list may list.

#### `maxRevocationReasonLength`

Value: 200 characters. Longest revocation `reason`.

#### `maxRevocationSequence`

Value: 2147483647. Largest `sequence` of a revocation list.

#### `maxRevocationListDepth`

Value: 5. Nesting of the revocation list format.

## Permissions

A manifest asks for what the plugin needs. The app shows every request to the user before installing, and the host refuses everything else. This page lists the requests and the rules the host applies to them. The [manifest reference](manifest.md) lists every manifest field. Examples below come from the shared vectors that the app runs too.

### Capabilities

A manifest declares at least one capability: `search`, `source`, `account`, `metadata`, `progress-sync`, `texts`. Each capability requires entry points, which [the entry points reference](entry-points.md#capabilities) lists. A plugin that declares `account` must also set `permissions.secureStorage` to `true` and list its sign-in domains.

### What the manifest asks for

| Manifest field | Type | What it means |
| --- | --- | --- |
| `permissions.network` | `readonly string[]` | The manifest's `permissions.network`: a non-empty list grants `host.fetch`. `"*"` means any public website (API 1.3). |
| `permissions.secureStorage` | `boolean` | The manifest's `permissions.secureStorage`: `true` grants `host.secureStorage`. |
| `permissions.signIn` | `readonly string[]` | The manifest's `permissions.signIn`: required (non-empty) with `account`, absent without it. |

A grant adds a member to `host`. Without the grant the member does not exist at run time, and using it is a compile error.

| Grant | What it is |
| --- | --- |
| `network` | `permissions.network` lists at least one domain: grants `host.fetch`. |
| `secureStorage` | `permissions.secureStorage` is `true`: grants `host.secureStorage`. |
| `account` | The `account` capability is declared: grants `host.auth`. |

Without a grant the compiler reports one of:

- `host.fetch needs a network domain in permissions.network`
- `host.secureStorage needs permissions.secureStorage: true`
- `host.auth needs the account capability (and permissions.signIn)`

### What the user reads

The user reads a plain-language line for each capability and permission before installing, and on the plugin's detail screen. You cannot change these lines. They are written in the app, not in your manifest.

| Manifest | The user reads |
| --- | --- |
| `search` | "Search its catalogue" |
| `source` | "Source: find and download audiobooks" |
| `account` | "Sign in to your account and use credits with your confirmation" |
| `metadata` | "Metadata: look up book details such as covers and descriptions" |
| `progress-sync` | "Progress sync: save your listening progress with its service" |
| `texts` | "Texts: find and download ebooks to read alongside audiobooks" |
| `permissions.network` with entries | "Connects to these websites", then every entry, in manifest order. A wildcard entry also shows "Any subdomain of" and its domain. |
| `permissions.network` with `"*"` | A warning, "Can contact any website", with "This plugin isn't limited to a list of websites. It can send what you type into it to any site." With secret settings or secure storage the second sentence says "what you type into it, including keys you enter,". Named entries are still listed. |
| `permissions.network` empty | "This plugin can't connect to any website." |
| `permissions.secureStorage` is `true` | "Stores sign-in tokens securely on this device" |
| `permissions.signIn` | "Signs in at" and each sign-in domain |

The user always sees every domain in full. Declare only the domains the plugin needs, and use `"*"` only when you cannot know them in advance.

### Network access

`permissions.network` lists the hosts `host.fetch` may reach. An empty list means no network access. The list holds at most 64 entries ([`maxNetworkPatterns`](#maxnetworkpatterns)). An entry is a bare host name or one wildcard label followed by a host name.

- An exact entry, such as `librivox.org`, allows that host and not its subdomains.
- A wildcard entry, such as `*.archive.org`, allows hosts exactly one label below it, and not the host itself. List both to allow both.
- The host normalises each entry: it lowercases ASCII, removes one trailing dot and turns a Unicode label into its A-label. Two entries that are equal after normalising are duplicates.
- The host refuses an IP address, a local or reserved name, a public suffix and a wildcard on a public suffix.
- The entry `*`, since API 1.3, allows any public website. It may stand beside named hosts. It never allows an IP address, a single-label name, a local or reserved name, or a name under `.test`. A manifest that declares an earlier API version is refused. See [Contact any website](../guides/security.md#contact-any-website).

Entries the host accepts and refuses:

| Entry | Result | Why |
| --- | --- | --- |
| `librivox.org` | accepted as `librivox.org` | An exact host. |
| `*.archive.org` | accepted as `*.archive.org` | A single-level wildcard. |
| `LibriVox.ORG` | accepted as `librivox.org` | ASCII is lowercased. |
| `librivox.org.` | accepted as `librivox.org` | One trailing dot is removed. |
| `bücher.example` | accepted as `xn--bcher-kva.example` | A Unicode label becomes its A-label. |
| `user.github.io` | accepted as `user.github.io` | A name below a PRIVATE-section suffix (github.io) is a normal host. |
| `https://librivox.org` | refused: not a bare host name (a scheme, port, path, user info or other text) | A scheme. |
| `librivox.org:443` | refused: not a bare host name (a scheme, port, path, user info or other text) | A port. |
| `librivox.org/api` | refused: not a bare host name (a scheme, port, path, user info or other text) | A path. |
| `user@librivox.org` | refused: not a bare host name (a scheme, port, path, user info or other text) | Userinfo. |
| `192.168.1.10` | refused: an IP address, in any notation | An IPv4 literal. |
| `[::1]` | refused: an IP address, in any notation | A bracketed IPv6 literal. |
| `localhost` | refused: a local or reserved name such as `localhost` or `.local` | localhost. |
| `printer.local` | refused: a local or reserved name such as `localhost` or `.local` | An mDNS name. |
| `myhost` | refused: a single label, such as a top-level domain | A single label. |
| `co.uk` | refused: a public suffix | co.uk is a public suffix. |
| `*.com` | refused: a wildcard on a public suffix | A wildcard on a top-level domain. |
| `**.example.org` | refused: a wildcard that is not one leading `*.` label | Two stars in the first label. |
| `a.*.example.org` | refused: a wildcard that is not one leading `*.` label | A wildcard in the middle. |
| `exa_mple.org` | refused: not a valid host name | An underscore. |

How an allowlist matches a host:

| Allowlist | Host | Result | Why |
| --- | --- | --- | --- |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `example.org` | allowed | An exact host matches itself. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `EXAMPLE.ORG` | allowed | Case does not matter. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `a.cdn.example.org` | allowed | A wildcard matches one more label. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `www.example.org` | refused | An exact entry does not cover subdomains. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `cdn.example.org` | refused | A wildcard does not cover its apex. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `a.b.cdn.example.org` | refused | A wildcard covers exactly one label. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `example.org.evil.com` | refused | The allowed name inside an attacker domain. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `example.org:443` | refused | A port in the host. |
| `example.org`, `*.cdn.example.org`, `bücher.example` | `127.0.0.1` | refused | IPv4 literal. |
| `*` | `example.net` | allowed | A public name nobody listed. |
| `*` | `printer` | refused | A single label is a name on the local network. |
| `*` | `93.184.216.34` | refused | An IPv4 literal. |
| `*` | `mock-store.golpo.test` | refused | A name under test must be named. |

The host checks every redirect hop against the allowlist again, and every hop must use `https` on port 443 and carry no user info. A redirect target of these kinds:

| Target | Result | Why |
| --- | --- | --- |
| `https://tracker.example/` | refused: `network` reason `domain-not-allowed` | Redirect off the allowlist is blocked. |
| `http://cdn.example.org/ok` | refused: `network` reason `domain-not-allowed` | Every hop must be https. |
| `https://127.0.0.1/` | refused: `network` reason `domain-not-allowed` | IP literals never match. |
| `https://cdn.example.org@evil.test/` | refused: `network` reason `domain-not-allowed` | The host is evil.test. |
| `https://cdn.example.org:8443/ok` | refused: `network` reason `domain-not-allowed` | Only port 443. |
| `https://cdn.example.org/ok` | followed | Allowed; reaches only cdn.example.org. |

The host also checks the addresses a name resolves to. It refuses the request when any address is not public:

| Addresses | Result | Why |
| --- | --- | --- |
| `127.0.0.1` | refused: `network` reason `address-not-allowed` | RFC 1122 loopback. |
| `10.0.0.5` | refused: `network` reason `address-not-allowed` | DNS rebinding to a private address is blocked. |
| `192.168.1.1` | refused: `network` reason `address-not-allowed` | RFC 1918. |
| `169.254.169.254` | refused: `network` reason `address-not-allowed` | Link-local metadata service. |
| `fc00::1` | refused: `network` reason `address-not-allowed` | RFC 4193. |
| `::ffff:127.0.0.1` | refused: `network` reason `address-not-allowed` | Embedded private address is blocked. |
| `93.184.215.14`, `10.0.0.5` | refused: `network` reason `address-not-allowed` | Every address of an answer is vetted. |

### Secure storage permission

`host.secureStorage`: a private store in the platform keychain, granted only with `permissions.secureStorage: true`. Keys are 1 to 64 characters of `A-Z a-z 0-9 _ -` ([`maxSecureStorageKeyChars`](#maxsecurestoragekeychars)), values strings of at most 8 KiB of UTF-8 ([`maxSecureStorageValueBytes`](#maxsecurestoragevaluebytes)), at most 32 entries ([`maxSecureStorageEntries`](#maxsecurestorageentries)). Failures reject with `plugin-fault` reasons `invalid-argument`, `storage-quota`, `secure-storage-unavailable` or `host-error`, or `rate-limited` reason `secure-storage-locked` (retry after 60 seconds, [`secureStorageLockedRetryAfterSeconds`](#securestoragelockedretryafterseconds)).

### Sign-in domains

`permissions.signIn` lists the exact hosts a sign-in page may use. It is required, and not empty, with the `account` capability, and refused without it. It holds at most 64 entries ([`maxSignInDomains`](#maxsignindomains)). Each entry follows the network entry rules, except that a wildcard is refused. The network allowlist must match each sign-in host.

| Case | Result |
| --- | --- |
| account, network *.mockstore.test and sign-in login.mockstore.test. | accepted |
| A sign-in host covered by an exact network entry. | accepted |
| account without permissions.signIn. | refused: `manifest.inconsistent-permissions` at `permissions.signIn` |
| signIn declared without account. | refused: `manifest.inconsistent-permissions` at `permissions.signIn` |
| A sign-in host no network entry matches. | refused: `manifest.invalid-permission` at `permissions.signIn[0]` |
| A wildcard network entry does not cover its apex. | refused: `manifest.invalid-permission` at `permissions.signIn[0]` |
| A wildcard network entry covers one label only. | refused: `manifest.invalid-permission` at `permissions.signIn[0]` |
| A sign-in entry must be an exact host, never a wildcard. | refused: `manifest.invalid-permission` at `permissions.signIn[0]` |
| 65 sign-in hosts; the error names the list. | refused: `manifest.invalid-permission` at `permissions.signIn` |

`host.auth`: exists only when the manifest declares the `account` capability (and so `permissions.signIn`). The host shows its own warning first for a plugin that is not first-party. `openSignIn` rejects with `auth-required` reason `cancelled` (the user closed the sheet), `sign-in-unavailable` or `sign-in-during-acquire` (always, while `acquire` runs), `rate-limited` reason `sign-in-busy` (another sheet is open), or `plugin-fault` reasons `invalid-argument` and `sign-in-domain-not-allowed`. Always send an OAuth `state` and a PKCE challenge and check `state` before using the code.

The sign-in start URL: at most 4096 characters, `https` on port 443 without user info, and its host must be exactly one of `permissions.signIn` (no subdomain). Otherwise the call rejects with `plugin-fault` reason `sign-in-domain-not-allowed` and no sheet opens.

The only address that completes this plugin's sign-in sheet: send it to the store as the OAuth redirect address, as given. `golpo-plugin://callback/<plugin id>` in the store edition, `golpo-open-plugin://callback/<plugin id>` in the open edition. A string, not a function.

### Rules between fields

| Case | Result |
| --- | --- |
| An empty list. | refused: `manifest.missing-field` at `capabilities` |
| filesystem is not a capability. | refused: `manifest.unknown-capability` at `capabilities[0]` |
| permissions.network is required (an empty list means no access). | refused: `manifest.missing-field` at `permissions.network` |
| permissions.secureStorage is required. | refused: `manifest.missing-field` at `permissions.secureStorage` |
| account with secureStorage false. | refused: `manifest.inconsistent-permissions` at `permissions.secureStorage` |
| secureStorage true without the account capability is allowed. | accepted |

### Settings

A manifest may declare settings that the user edits in the app. The settings reference is part of the manifest reference. These limits bound them:

| Limit | Value |
| --- | --- |
| [`maxSettings`](#maxsettings) | 30 |
| [`settingKeyMaxLength`](#settingkeymaxlength) | 40 characters |
| [`settingLabelMaxLength`](#settinglabelmaxlength) | 40 characters |
| [`maxOptions`](#maxoptions) | 50 |
| [`optionValueMaxLength`](#optionvaluemaxlength) | 100 characters |
| [`stringDefaultMaxLength`](#stringdefaultmaxlength) | 500 characters |
| [`secretSettingMaxChars`](#secretsettingmaxchars) | 1024 characters |

### What this page does not generate

This page lists the permissions and the rules that the types, the shared vectors and `limits.json` state. It does not list every manifest field. The [manifest reference](manifest.md) owns the full field list, with each type and rule.

## Trust levels

Golpo v1 has exactly two trust levels: `first-party` and `unverified`. The app decides when it installs a package, from its signature. A signature is a detached `signature` file, made with `golpo-plugin sign`. A package is `first-party` only when a key in the app's trust store signed it. The trust store holds the first-party keys that ship inside the app. Every other package is `unverified`: unsigned, or signed by any other key.

| How the package is signed | Trust level | Cases in the shared package vectors |
| --- | --- | --- |
| Signed by a key in the app's first-party key file. | `first-party` | 10 |
| Signed by a key that is not first-party and that the app already pins. | `unverified` | 1 |
| Signed by a key that is not first-party and that the app has not seen. | `unverified` | 1 |
| Not signed. | `unverified` | 15 |

A third party cannot obtain `first-party`: the keys are fixed in the app, and the private key stays with Golpo. A plugin you publish is `unverified`, signed or not. Sign it anyway: the app pins the key, so only you can update the plugin.

### What each level means to the user and to your plugin

Golpo shows the trust level wherever it names a plugin.

- **Plugin list and detail screen.** A first-party plugin carries the badge "Golpo" and the text "Made and signed by Golpo." Every other plugin carries the badge "Unverified" and the text "Golpo can't confirm who made this plugin. Only use it if you trust its author." A screen reader says "first-party plugin" or "unverified plugin".
- **Install.** The consent screen shows the badge, the signer's key fingerprint and every permission. For an unverified plugin it also shows a danger-coloured warning, "Unverified plugin — Golpo cannot confirm who made this". The Install button stays disabled until the user ticks "I understand the risk". For an unverified plugin with the `account` capability the screen adds "This plugin will ask for your store password and can use your credits. Only install it if you trust its author." An install from a link to a `manifest.json` gets the same warning.
- **Sign-in.** The host shows a sign-in warning before every sign-in sheet of an unverified plugin: its own sheet titled "Unverified plugin". It says that Golpo has not verified the plugin and that the plugin will see the account the user signs in to. The user must choose "Continue to sign in", which can be tapped only after 600 milliseconds. There is no "do not show again". First-party plugins are never warned.

What this means for your plugin:

- The warnings belong to the host. No argument, setting or manifest field suppresses them, and your code cannot detect them. If the user cancels, `openSignIn` rejects with `auth-required` reason `cancelled`, as when the user closes the sheet.
- The sandbox, the limits and the permission rules are the same for both levels. A first-party plugin gets no extra permission.
- An unverified plugin that is signed has its key pinned. A later update must be signed by the pinned key or by a valid rotation of it. An unsigned package never replaces a signed plugin.
- Both editions of the app install an unverified plugin, with the same warnings and the same consent screen.
