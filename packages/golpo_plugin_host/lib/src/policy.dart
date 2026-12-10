/// Host limits (design D17: every limit is a constant in this file).
///
/// Task 2.17 of add-plugin-runtime collects the remaining sandbox, fetch and
/// storage limits here; task 5.10 adds the `GOLPO_STORE_SAFE` constant. Only
/// the package limits used by the archive reader exist so far.
library;

/// The manifest limit (256 KB) is owned by the strict manifest reader in
/// `golpo_core` and re-exported here so every package limit is reachable from
/// this file.
export 'package:golpo_core/golpo_core.dart' show maxManifestBytes;

/// App Store-safe mode (design D10): on in the store flavour, where only the
/// bundled first-party plugins exist and every other way of adding code is
/// absent. It is a compile-time constant read from the build define
/// `GOLPO_STORE_SAFE` (`--dart-define=GOLPO_STORE_SAFE=true`), so the
/// sideloading paths are unreachable in a store build and nothing at run time
/// can change it. This is the only place the define is read; everything else
/// asks this constant or [resolveStoreSafe].
///
/// A build that passes no define is the open flavour (`false`), the same
/// default `flutter test` and `dart test` use. The store flavour must pass
/// `true` explicitly; add-open-distribution's flavour constants assert that
/// `GOLPO_FLAVOUR` and this define agree and its build targets always pass
/// both (see docs/store-safe-mode.md).
const bool golpoStoreSafe = bool.fromEnvironment('GOLPO_STORE_SAFE');

/// Whether safe mode applies when a caller asks for [requested] (null: the
/// build's own setting). The result is never weaker than [golpoStoreSafe]:
/// an explicit `false` cannot relax a store build, while an explicit `true`
/// still turns safe mode on in an open build (tests, previews).
bool resolveStoreSafe(bool? requested) =>
    golpoStoreSafe || (requested ?? false);

/// Largest total uncompressed size of a plugin package: 5 MB (plugin-package
/// spec, "Package layout"). Also the budget of the streamed package download
/// (design D14) and of an unpacked package (spec, "Unpacked form size
/// limits").
const int maxPackageBytes = 5 * 1024 * 1024;

/// Largest icon: 256 KB (spec, "Package layout").
const int maxIconBytes = 256 * 1024;

/// Largest detached `signature` file. The spec sets no number; the file is a
/// small JSON object (`keyId`, `alg`, `sig`, design D9), so 16 KB is generous
/// and keeps a hostile package from using it as filler.
const int maxSignatureBytes = 16 * 1024;

/// Largest archive container accepted, compressed: the 5 MB content budget
/// plus 64 KB for zip headers. Anything larger cannot hold a valid package
/// (stored entries are never smaller than their content) and is refused
/// before it is parsed.
const int maxArchiveBytes = maxPackageBytes + 64 * 1024;

/// Most entries a package archive may list. A valid package has at most 4
/// (manifest, bundle, icon, signature); a few more are parsed so the error
/// can name the unexpected entry, and anything beyond this is refused before
/// the central directory is read.
const int maxArchiveEntries = 16;

/// Longest entry name accepted, in bytes.
const int maxEntryNameBytes = 255;

/// Longest bundle or icon file name a manifest may give for an archive.
const int maxPackageFileNameLength = 100;

/// Largest serialised value crossing the sandbox boundary in either
/// direction: 2 MB of JSON (plugin-sandbox spec, "Output size limit").
/// Enforced in C by the shim; must equal `GOLPO_QJS_MAX_VALUE_BYTES`.
const int maxPluginValueBytes = 2 * 1024 * 1024;

/// Deepest nesting of arrays and objects in such a value: 32.
/// Must equal `GOLPO_QJS_MAX_VALUE_DEPTH`.
const int maxPluginValueDepth = 32;

/// Heap limit of one plugin runtime: 64 MB (plugin-sandbox spec, "Memory
/// limit"; design D4).
const int pluginHeapLimitBytes = 64 * 1024 * 1024;

/// JavaScript stack limit of one plugin runtime: 512 KB (design D4), below
/// the worker thread's native stack.
const int pluginStackLimitBytes = 512 * 1024;

/// CPU budget of one entry-point invocation, and of evaluating a bundle's
/// top-level code at load: 2 seconds of interpreter time (plugin-sandbox
/// spec, "CPU time limit per call" and "Top-level code limited at load").
const Duration pluginCpuBudget = Duration(seconds: 2);

/// How long a worker isolate asked to dispose of its runtime may take to
/// exit before it is killed (design D4's 2 second grace).
const Duration pluginWorkerExitGrace = Duration(seconds: 2);

/// Wall-clock deadline of an entry-point invocation whose entry point has
/// no entry in [pluginCallDeadlines]: 30 seconds (plugin-sandbox spec,
/// "Wall-clock call duration limit"). It covers the whole call, host waits
/// included; only a host-owned sheet waiting for the user pauses it (task
/// 2.19).
const Duration pluginCallDeadline = Duration(seconds: 30);

/// Per-entry-point wall-clock deadlines that differ from
/// [pluginCallDeadline]: 120 seconds for `signIn`, `acquire` and
/// `getDownload` (same spec requirement).
const Map<String, Duration> pluginCallDeadlines = {
  'acquire': Duration(seconds: 120),
  'getDownload': Duration(seconds: 120),
  'signIn': Duration(seconds: 120),
};

/// The wall-clock deadline of a call to [entryPoint].
Duration pluginCallDeadlineFor(String entryPoint) =>
    pluginCallDeadlines[entryPoint] ?? pluginCallDeadline;

/// Wall-clock deadline of a load: spawning the worker, reading and hashing
/// the bundle, evaluating its top-level code (itself bounded by
/// [pluginCpuBudget]) and checking entry points. The spec sets no number;
/// 10 seconds is far above a healthy load (well under a second) and below
/// the shortest call deadline, so a stuck load never holds a caller longer
/// than a stuck call would.
const Duration pluginLoadDeadline = Duration(seconds: 10);

/// How long the worker may take to confirm a cancel (a timed-out or
/// cancelled call, a timed-out load) before it is abandoned: 2 seconds
/// (design D4).
const Duration pluginCancelGrace = Duration(seconds: 2);

/// How long an abandoned worker may keep running before it is killed
/// immediately. At abandonment it is killed "before its next event", which
/// lets a worker stuck in native code free its own runtime when it returns;
/// a worker still running after this delay is wedged in Dart code (a host
/// bug) and is interrupted where it is, leaving its runtime to the garbage
/// collector's finalizer.
const Duration pluginAbandonedWorkerKillDelay = Duration(seconds: 10);

/// Most abandoned workers of one plugin that may still be running (not yet
/// exited) when a new load starts; a load beyond this fails with
/// `plugin-fault` reason `runtime-error`. Bounds what one runaway plugin can
/// hold (each abandoned worker keeps a thread and up to its heap limit
/// until it returns); fault counting (task 2.8) suspends it long before.
const int pluginMaxAbandonedWorkers = 2;

/// Most calls of one plugin that may wait while another of its calls runs:
/// 4 (plugin-sandbox spec, "Concurrency per plugin": with one call running,
/// 4 more are queued and the 6th call fails with `rate-limited`).
const int pluginMaxQueuedCalls = 4;

/// The `retryAfterSeconds` hint of a `rate-limited` refusal by the
/// scheduler. The spec sets no number; a queue slot frees as soon as one
/// call ends, so the hint is short and a caller's back-off (task 4.9) does
/// not shut the entry point out for long.
const int pluginQueueRetryAfterSeconds = 1;

/// Longest a call may wait in its plugin's queue before it starts; it then
/// fails with `rate-limited` reason `queue-wait`. The spec is silent on
/// queued time: a call's own wall-clock deadline starts when it starts
/// running, and this separate bound keeps a caller behind four slow calls
/// from waiting minutes for an answer. Twice the default call deadline.
const Duration pluginQueueWaitLimit = Duration(seconds: 60);

/// Faults within [pluginFaultWindow] that suspend a plugin: 5
/// (plugin-sandbox spec, "Crash containment").
const int pluginFaultSuspendThreshold = 5;

/// The sliding window faults are counted in: 10 minutes. A fault exactly
/// this old no longer counts.
const Duration pluginFaultWindow = Duration(minutes: 10);

/// Most array items in such a value: 5,000 array elements (holes included)
/// summed over the whole value (spec: "5,000 array items"); object
/// properties do not count and are bounded by [maxPluginValueBytes]. Must
/// equal `GOLPO_QJS_MAX_VALUE_ITEMS`.
const int maxPluginValueItems = 5000;

/// Longest search text, author or narrator the app may pass to a plugin
/// (`PluginGateway.search`, task 4.4): 256 characters. The spec sets no
/// number; it matches the longest opaque id so one bound covers every string
/// argument.
const int maxGatewayQueryChars = 256;

/// How long the gateway keeps an entry point shut after a `rate-limited`
/// answer that gave no `retryAfterSeconds` (texts today; task 4.9 applies it
/// to every entry point). The spec sets no number; one minute matches
/// "Try again in a minute" and the progress sync's own default.
const Duration gatewayDefaultBackoff = Duration(seconds: 60);

/// Most calls `PluginGateway.freshTextDownload` makes to get a descriptor
/// that does not need a refresh. A plugin whose descriptors are always
/// expired (or a device clock far ahead of the plugin's) would otherwise be
/// called forever.
const int maxTextDescriptorRefreshAttempts = 3;

/// Longest title of a metadata lookup: the contract's own title limit (300)
/// bounds what the app sends as it bounds what a plugin returns.
const int maxGatewayMetadataTitleChars = 300;

/// Longest author name of a metadata lookup (the contract's person limit).
const int maxGatewayMetadataPersonChars = 200;

/// Most host requests one call may have outstanding (sent to a host service
/// and not yet answered). Must equal `GOLPO_QJS_MAX_HOST_PENDING`; beyond it
/// the shim rejects the plugin's promise with reason `host-call-limit`, and
/// the main isolate treats a worker exceeding it as a protocol violation.
const int maxHostCallsInFlight = 64;

/// Longest plugin log message delivered to the log sink, in UTF-16 code
/// units; longer messages are cut and end in an ellipsis. The spec bounds
/// the per-plugin log at 1,000 entries or 512 KB (plugin-sandbox spec,
/// "Per-plugin structured logs"); a 2,000 character cap keeps one entry far
/// below that.
const int maxLogMessageChars = 2000;

/// Longest JSON text of a log entry's `fields` object; larger fields are
/// dropped from the entry (and the message says so).
const int maxLogFieldsChars = 4000;

/// Most plugin log entries delivered per call (and per bundle load). Further
/// entries are dropped and counted, and one host notice reports the count
/// when the call ends, so a plugin spamming its log cannot flood the main
/// isolate (the store keeps the most recent 1,000 per plugin anyway).
const int maxLogEntriesPerCall = 200;

/// How long a loaded runtime may stay ready with nothing running or queued
/// before it is unloaded: 5 minutes (plugin-sandbox spec, "Deterministic
/// lifecycle"). The next call reloads it; plugin storage persists, in-memory
/// plugin globals do not.
const Duration pluginIdleUnloadAfter = Duration(minutes: 5);

/// Most runtimes loaded (loading, ready or busy) at once: 6 (design D4).
/// A plugin needing a 7th evicts the least recently used idle runtime; when
/// none is idle its call waits in its own queue for a slot.
const int pluginMaxLoadedRuntimes = 6;

/// Most entries the log store keeps per plugin; older ones are evicted in the
/// same transaction as the insert that exceeds the bound (plugin-sandbox
/// spec, "Per-plugin structured logs").
const int maxLogEntriesPerPlugin = 1000;

/// Most stored bytes of log entries per plugin (512 KB). A stored entry
/// counts the UTF-8 length of its message, plus the UTF-8 length of its
/// fields JSON (0 when it has none), plus [logRowOverheadBytes].
const int maxLogBytesPerPlugin = 512 * 1024;

/// The fixed per-row cost added to every stored log entry's size, standing
/// for the ids, timestamp, level, call id and entry point columns and the
/// index entry. A deliberate round figure, not a measurement.
const int logRowOverheadBytes = 64;

/// Most log entries the log store holds in memory while waiting for the next
/// flush. When a flood exceeds it the oldest buffered entries are dropped
/// and counted, and the flush records a host notice with the count.
const int maxBufferedLogEntries = 500;

/// How many buffered log entries make the store flush without waiting for
/// [logFlushDelay].
const int logFlushBatchEntries = 100;

/// How long the log store waits after the first buffered entry before it
/// writes the buffer in one transaction.
const Duration logFlushDelay = Duration(milliseconds: 250);

/// Longest plugin error message kept in a `PluginReportedError`, in UTF-16
/// code units (plugin-host-api spec, "Plugin message is not trusted as
/// markup": "truncated to 200 characters").
const int maxPluginErrorMessageChars = 200;

/// Largest `retryAfterSeconds` honoured from a plugin's `rate-limited`
/// error: 1 hour. The spec sets no number; a larger value is clamped so a
/// plugin cannot shut one of its entry points out for days by mistake.
const int maxPluginRetryAfterSeconds = 3600;

/// Shortest registered secret, in UTF-16 code units after trimming, that log
/// redaction matches by value (plugin-sandbox spec, "Secret redaction in
/// logs"; the spec names no length, so 6 is our choice). Shorter values
/// would shred ordinary text; the pattern rules still apply to them.
const int minRedactedSecretChars = 6;

/// Longest registered secret matched by value. A longer one cannot appear
/// whole in a stored entry (messages and fields are capped well below it);
/// the JSON string leaves of such a value are still registered.
const int maxRedactedSecretChars = 4096;

/// Most secrets registered per plugin for log redaction; adding another
/// forgets the oldest.
const int maxRedactedSecretsPerPlugin = 128;

/// Most rewrite passes log redaction makes over one string before it gives
/// up and replaces the whole string with the redaction marker.
const int maxRedactionPasses = 4;

/// Deepest nesting of a log entry's fields that redaction walks; anything
/// deeper is replaced by the redaction marker.
const int maxRedactionDepth = 64;

/// Work units (characters and automaton steps scanned) log redaction may
/// spend per UTF-16 code unit of a string, per pass, before it gives up and
/// replaces the string with the redaction marker. Every scanner is linear,
/// so legitimate input stays far below it; it is a hard backstop.
const int redactionWorkPerChar = 400;

/// Largest response body of one `host.fetch`, counted after decompression:
/// 10 MB (plugin-host-api spec, "Fetch limits and isolation"). The secure
/// HTTP client stops reading there and fails with `network` reason
/// `response-too-large`.
const int fetchMaxResponseBytes = 10 * 1024 * 1024;

/// Most redirects one fetch follows: 5 (plugin-host-api spec, "Fetch
/// redirect and address safety"). A sixth redirect response fails the
/// request with `network` reason `too-many-redirects`.
const int fetchMaxRedirects = 5;

/// Longest DNS lookup of one hop. The spec sets no number; the overall
/// 20 second fetch deadline (task 3.4) bounds a whole request anyway.
const Duration fetchDnsTimeout = Duration(seconds: 10);

/// Longest TCP connect plus TLS handshake of one hop, across every vetted
/// address tried. The spec sets no number.
const Duration fetchConnectTimeout = Duration(seconds: 10);

/// Longest wait from sending a request until the complete response head
/// has arrived. An absolute bound, so a server dripping header bytes cannot
/// hold the connection. The spec sets no number.
const Duration fetchResponseHeadTimeout = Duration(seconds: 10);

/// Longest gap between two body chunks while the reader is listening (and
/// before it starts listening) before the response is aborted with
/// `network` reason `timeout`. The spec sets no number.
const Duration fetchIdleTimeout = Duration(seconds: 10);

/// Longest URL accepted for a request or a redirect target, in UTF-16 code
/// units. The spec sets no number.
const int fetchMaxUrlLength = 8 * 1024;

/// Most request headers one request may carry. The spec sets no number.
const int fetchMaxRequestHeaders = 64;

/// Largest total size of the request headers (names plus values). The spec
/// sets no number.
const int fetchMaxRequestHeaderBytes = 32 * 1024;

/// Largest response head accepted (names plus values of all headers). The
/// `dart:io` parser already refuses heads over 1 MB while reading; a head
/// above this smaller bound fails with `network` reason
/// `response-too-large` before anything reaches plugin code. The spec sets
/// no number.
const int fetchMaxResponseHeaderBytes = 64 * 1024;

/// Largest gzip member header of a `Content-Encoding: gzip` response body,
/// optional fields (FEXTRA, FNAME, FCOMMENT, FHCRC) included. The fields
/// are only checked and skipped, never stored; a longer header fails with
/// `network` reason `protocol-error` instead of streaming forever without
/// output. Real servers send 10 to a few hundred bytes. RFC 1952 sets no
/// number.
const int fetchMaxGzipHeaderBytes = 16 * 1024;

/// Most addresses of one DNS answer that are tried when connecting. Every
/// address of the answer is vetted, and one that is not public fails the
/// request, whether or not it would have been tried.
const int fetchMaxResolvedAddresses = 16;

/// Overall deadline of one `host.fetch`, redirects, queueing behind the
/// concurrency limit and the body included: 20 seconds (plugin-host-api
/// spec, "Fetch limits and isolation"). Expiry fails with `network` reason
/// `timeout`.
const Duration fetchDeadline = Duration(seconds: 20);

/// Most `host.fetch` requests of one plugin in flight at once: 6 (spec,
/// "Fetch limits and isolation"). Further requests wait for a free slot.
const int fetchMaxConcurrent = 6;

/// Longest `User-Agent` a plugin may set, in printable ASCII characters
/// (spec, "Plugin-set User-Agent"): 256.
const int fetchMaxUserAgentChars = 256;

/// Most bytes one plugin may keep in `host.storage`: 1 MB (plugin-host-api
/// spec, "Private key-value storage"). An entry counts the UTF-8 length of
/// its key, plus the UTF-8 length of its value as compact JSON text, plus
/// [storageEntryOverheadBytes]; a plugin's usage is the sum over its
/// entries, and replacing a value counts only the difference.
const int pluginStorageQuotaBytes = 1024 * 1024;

/// The fixed per-entry cost added to every stored entry, standing for the
/// row and index overhead, so many tiny entries cannot dodge the quota. A
/// deliberate round figure, not a measurement. The spec sets no number.
const int storageEntryOverheadBytes = 64;

/// Longest storage key, in UTF-16 code units (what JavaScript's
/// `key.length` counts): 256 (spec: "256-character keys").
const int maxStorageKeyChars = 256;

/// Most entries one plugin may store, which also bounds what `keys()`
/// returns. The spec sets no number; a new key beyond it fails with
/// `storage-quota` like any other quota.
const int maxStorageEntries = 1000;

/// Most entries one plugin may keep in secure storage: 32 (plugin-host-api
/// spec, "Private secure storage"). Overwriting an existing key does not
/// add an entry.
const int maxSecureStorageEntries = 32;

/// Largest secure-storage value: 8 KB, measured as the UTF-8 length of the
/// string (plugin-host-api spec, "Private secure storage").
const int maxSecureStorageValueBytes = 8 * 1024;

/// Longest secure-storage key, in characters. The spec sets no number; keys
/// are names such as `refresh`, so 64 is generous (key-value storage allows
/// 256).
const int maxSecureStorageKeyChars = 64;

/// The `retryAfterSeconds` of the `rate-limited` refusal a secure-storage
/// call gets while the device keeps the keychain locked (before the first
/// unlock after a restart). The spec sets no number.
const int secureStorageLockedRetryAfterSeconds = 60;

/// How long a `SpendConfirmation` stays redeemable after the user's tap: 60
/// seconds. The spec sets no number. The app redeems it at once (the tap
/// starts the `acquire` call), so the lifetime only bounds how long a
/// confirmation kept by mistake (a stale screen, a queued retry) could still
/// spend; it does not bound the call itself, which has its own deadline in
/// [pluginCallDeadlines].
const Duration spendConfirmationLifetime = Duration(seconds: 60);

/// Random bytes in a `SpendConfirmation` token: 16 (128 bits, from
/// `Random.secure`), sent as 22 base64url characters without padding.
const int spendConfirmationTokenBytes = 16;

/// Largest `name=value` of one cookie, in UTF-8 bytes: 4096 (RFC 6265bis).
/// A longer `Set-Cookie` is ignored.
const int cookieMaxNameValueBytes = 4096;

/// Longest cookie attribute value, in bytes: 1024 (RFC 6265bis). A longer
/// attribute is ignored (the cookie is kept without it).
const int cookieMaxAttributeValueBytes = 1024;

/// Most attributes of one `Set-Cookie` that are read; later ones are ignored.
const int cookieMaxAttributes = 32;

/// Most `Set-Cookie` headers of one response that are read.
const int cookieMaxPerResponse = 50;

/// Most cookies the jar of one plugin keeps for one host (or `Domain`).
const int cookieMaxPerHost = 50;

/// Most cookies one plugin's jar keeps.
const int cookieMaxPerPlugin = 200;

/// Most bytes one plugin's jar keeps: name, value, domain and path of every
/// cookie plus [cookieEntryOverheadBytes] each.
const int cookieMaxBytesPerPlugin = 256 * 1024;

/// Bytes counted for each cookie on top of its text.
const int cookieEntryOverheadBytes = 64;

/// Longest a cookie with `Expires` or `Max-Age` is kept: 400 days (RFC
/// 6265bis). A later expiry is cut to it.
const Duration cookieMaxLifetime = Duration(days: 400);

/// How long a session cookie (no `Expires`, no `Max-Age`) is kept after it
/// was set. The spec leaves open whether such cookies survive an app
/// restart; a store session that vanished at every restart would sign the
/// user out each time, so they persist, for this long.
const Duration cookieSessionLifetime = Duration(days: 30);

/// Most bytes of the `Cookie` header the jar adds to one request; cookies
/// beyond it (the last in send order) are left out.
const int cookieMaxHeaderBytes = 16 * 1024;

/// A cookie's last-use time is written back at most this often, so reading
/// cookies for a request does not cost a database write each time.
const Duration cookieLastAccessGranularity = Duration(hours: 1);

/// How long the installer waits for the consent hook to answer before it
/// treats the install as cancelled (task 5.4). The spec sets no number; it
/// only bounds how long a staged package can wait on an abandoned screen.
const Duration installConsentTimeout = Duration(minutes: 15);

/// Longest install source origin (a file name now, later a URL or
/// repository address) stored in `plugin_installs` or shown at consent, in
/// characters (task 5.4).
const int maxInstallOriginChars = 2048;

/// Longest plugin id or version used as a directory name under
/// `plugins/<id>/<version>/` (task 5.4; manifest ids are at most 100
/// characters).
const int maxInstallPathSegmentChars = 128;

/// Largest bundled-plugin index file (`assets/bundled/index.json`) the host
/// parses (task 5.5).
const int maxBundledIndexBytes = 64 * 1024;

/// Most packages a bundled-plugin index may list (task 5.5).
const int maxBundledPlugins = 64;
