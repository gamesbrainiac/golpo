/// Every limit the plugin host enforces (design D17: one authoritative table).
///
/// A reader looks here and nowhere else. Limits are grouped by area below;
/// every constant has a doc comment giving its unit and its spec or design
/// reference, and `tool/check_no_inline_limits.sh` fails when a limit literal
/// appears elsewhere in `lib/`. `policy_table.dart` lists every public limit
/// for the machine-readable export (`policy/limits.json`, read by the plugin
/// SDK).
///
/// `golpo_core` is a lower-level package that cannot import this file, so the
/// limits core itself enforces stay defined in core (one file per group) and
/// referenced from here: `ManifestLimits`, `maxManifestBytes`,
/// `maxManifestDepth` and `maxSafeInteger` (manifest and settings rules),
/// `ContractLimits` (result contracts, download descriptors, text downloads)
/// and `DomainAllowlist.maxPatterns`, all in `golpo_core`. `policy_table.dart`
/// lists them with the host limits. No number is written twice: the aliases
/// below only name the core value.
library;

import 'package:golpo_core/golpo_core.dart'
    show DomainAllowlist, ManifestLimits;

export 'package:golpo_core/golpo_core.dart' show maxManifestBytes;

// ==========================================================================
// Manifest (limits owned by golpo_core)
// ==========================================================================
// plugin-package spec, "Manifest": see `ManifestLimits`, `maxManifestBytes`
// (re-exported above) and `maxManifestDepth` in `golpo_core`.

/// Most network allowlist patterns a manifest may declare (plugin-package
/// spec; `DomainAllowlist.maxPatterns`, defined in core).
const int maxNetworkPatterns = DomainAllowlist.maxPatterns;

/// Most sign-in domains a manifest may declare (the same bound as the network
/// allowlist, `DomainAllowlist.maxPatterns`).
const int maxSignInDomains = DomainAllowlist.maxPatterns;

// ==========================================================================
// Contracts, downloads and text downloads (limits owned by golpo_core)
// ==========================================================================
// Result-contract bounds, download descriptor bounds and the 100 MiB text
// download ceiling are `ContractLimits` in `golpo_core`.

// ==========================================================================
// Sandbox and bridge
// ==========================================================================
// Limits of one plugin runtime and of what crosses the sandbox boundary
// (plugin-sandbox spec, design D4 and D5). The C shim keeps defaults of the
// value limits; tests assert they equal these.

/// Largest serialised value crossing the sandbox boundary in either
/// direction: 2 MB of JSON (plugin-sandbox spec, "Output size limit").
/// Enforced in C by the shim; must equal `GOLPO_QJS_MAX_VALUE_BYTES`.
const int maxPluginValueBytes = 2 * 1024 * 1024;

/// Deepest nesting of arrays and objects in such a value: 32.
/// Must equal `GOLPO_QJS_MAX_VALUE_DEPTH`.
const int maxPluginValueDepth = 32;

/// Most array items in such a value: 5,000 array elements (holes included)
/// summed over the whole value (spec: "5,000 array items"); object
/// properties do not count and are bounded by [maxPluginValueBytes]. Must
/// equal `GOLPO_QJS_MAX_VALUE_ITEMS`.
const int maxPluginValueItems = 5000;

/// Heap limit of one plugin runtime: 64 MB (plugin-sandbox spec, "Memory
/// limit"; design D4).
const int pluginHeapLimitBytes = 64 * 1024 * 1024;

/// JavaScript stack limit of one plugin runtime: 512 KB (design D4), below
/// the worker thread's native stack.
const int pluginStackLimitBytes = 512 * 1024;

/// Most host requests one call may have outstanding (sent to a host service
/// and not yet answered). Must equal `GOLPO_QJS_MAX_HOST_PENDING`; beyond it
/// the shim rejects the plugin's promise with reason `host-call-limit`, and
/// the main isolate treats a worker exceeding it as a protocol violation.
const int maxHostCallsInFlight = 64;

/// Most pending promise jobs one `runJobs` call of the sandbox drains, in
/// jobs; the default of its `max` argument.
const int pluginMaxJobsPerRun = 1 << 20;

/// Longest diagnostic text an `error` message may carry, in UTF-16 code units
/// (the shim bounds the thrown name at 128 bytes and the message at 4,096; a
/// refused value adds a path of at most 512).
const int maxWorkerErrorChars = 8192;

/// Longest host member name, in characters (`GOLPO_QJS_MAX_HOST_NAME_BYTES`).
const int maxHostMemberChars = 64;

/// Most host members (log members and async members together) the shim can
/// install (`GOLPO_QJS_MAX_HOST_MEMBERS`).
const int maxHostMembers = 32;

/// Most async host members one plugin may be granted: [maxHostMembers] less
/// the 4 log members that are always installed.
const int maxAsyncHostMembers = 28;

/// Longest entry point name in a worker error message, in UTF-16 code units.
const int maxEntryPointNameChars = 64;

/// Longest thrown error name accepted from a worker, in UTF-16 code units (the
/// shim bounds the name at 128 bytes; this is the protocol check on the wire value).
const int maxPluginErrorNameChars = 256;

/// Longest thrown error `code`, and `reason`, accepted from a worker or sent in
/// a host error, in UTF-16 code units.
const int maxPluginErrorCodeChars = 64;

/// Longest message of a host error returned to the plugin, in UTF-16 code
/// units; longer ones are cut.
const int maxHostErrorMessageChars = 1000;

// ==========================================================================
// Watchdog and scheduler
// ==========================================================================
// Deadlines, queueing, fault suspension and runtime lifecycle (plugin-
// sandbox spec, design D4).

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

/// Longest a call's wall-clock deadline may stay paused while host-owned
/// sheets wait for the user: 15 minutes (design D7 "Time"; plugin-sandbox
/// spec, "Wall-clock call duration limit": "such a sheet closes itself
/// after 15 minutes"). Counted per call over all its sheets together, so
/// a plugin cannot chain sheets to stay alive; at the cap the sheets
/// close and the call ends with `PluginCallCancelled` (not a fault).
const Duration pluginUserWaitCap = Duration(minutes: 15);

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

/// How long a loaded runtime may stay ready with nothing running or queued
/// before it is unloaded: 5 minutes (plugin-sandbox spec, "Deterministic
/// lifecycle"). The next call reloads it; plugin storage persists, in-memory
/// plugin globals do not.
const Duration pluginIdleUnloadAfter = Duration(minutes: 5);

/// Most runtimes loaded (loading, ready or busy) at once: 6 (design D4).
/// A plugin needing a 7th evicts the least recently used idle runtime; when
/// none is idle its call waits in its own queue for a slot, and after
/// [pluginPlacePatience] the scheduler makes room.
const int pluginMaxLoadedRuntimes = 6;

/// How long a call may wait for one of the [pluginMaxLoadedRuntimes] places
/// before the scheduler makes room, and how long a running call is safe from
/// that: 3 seconds (design D17 of add-search-and-downloads). With
/// [pluginCancelGrace] for a worker that does not answer, a waiting call
/// starts within 5 seconds.
const Duration pluginPlacePatience = Duration(seconds: 3);

// ==========================================================================
// Fetch and HTTP client
// ==========================================================================
// `host.fetch` and the secure HTTP client (plugin-host-api spec, "Fetch
// limits and isolation").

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

/// Overall deadline of one `host.fetch`, redirects, queueing behind the
/// concurrency limit and the body included: 20 seconds (plugin-host-api
/// spec, "Fetch limits and isolation"). Expiry fails with `network` reason
/// `timeout`.
const Duration fetchDeadline = Duration(seconds: 20);

/// Most `host.fetch` requests of one plugin in flight at once: 6 (spec,
/// "Fetch limits and isolation"). Further requests wait for a free slot.
const int fetchMaxConcurrent = 6;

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

/// Longest `User-Agent` a plugin may set, in printable ASCII characters
/// (spec, "Plugin-set User-Agent"): 256.
const int fetchMaxUserAgentChars = 256;

/// Input slice fed to the gzip decoder of a fetch response at a time, in bytes,
/// so the response-size budget is checked after each slice.
const int fetchGzipInputSliceBytes = 4096;

// ==========================================================================
// Cookies
// ==========================================================================
// The per-plugin cookie jar (RFC 6265bis limits and design choices).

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

/// Bytes of attributes allowed beyond [cookieMaxNameValueBytes] in one
/// `Set-Cookie` header before it is ignored unparsed.
const int cookieSetCookieSlackBytes = 16 * 1024;

/// `Max-Age` and similar second counts are clamped to plus or minus this many
/// seconds (2^40) before date arithmetic, so it cannot overflow.
const int cookieMaxAgeClampSeconds = 1 << 40;

// ==========================================================================
// Storage
// ==========================================================================
// `host.storage` (plugin-host-api spec, "Private key-value storage").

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

// ==========================================================================
// Secure storage
// ==========================================================================
// `host.secureStorage` (plugin-host-api spec, "Private secure storage").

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

// ==========================================================================
// Crypto
// ==========================================================================
// `host.crypto` (plugin-host-api spec, "Cryptographic helpers"; owner
// decision of 2026-12-15): secure random bytes and SHA-256 for every plugin.

/// Most bytes one `host.crypto.randomBytes` call returns: 1024. A PKCE
/// verifier or an OAuth `state` needs 32; the cap keeps one call's answer
/// small (1368 base64 characters).
const int maxCryptoRandomBytes = 1024;

/// Largest input of one `host.crypto.sha256` call: 64 KiB, measured as
/// the UTF-8 bytes of a string or the decoded bytes of `{base64}`. A PKCE
/// challenge hashes 43 bytes; the cap bounds the host's hashing work per
/// call (it runs in the plugin's worker isolate, outside the plugin's CPU
/// budget but within its call's deadline) and is checked before hashing.
const int maxCryptoHashInputBytes = 64 * 1024;

// ==========================================================================
// Plugin logs and redaction
// ==========================================================================
// The per-plugin structured log and secret redaction (plugin-sandbox spec,
// "Per-plugin structured logs" and "Secret redaction in logs"); plugin-
// reported errors (plugin-host-api spec).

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

/// Most request entries the log store keeps per plugin: 500, apart from the
/// plugin's own messages (log-plugin-requests spec, "Request entries are
/// bounded").
const int maxRequestLogEntriesPerPlugin = 500;

/// Most stored bytes of request entries per plugin (512 KB), counted like
/// [maxLogBytesPerPlugin] and apart from it.
const int maxRequestLogBytesPerPlugin = 512 * 1024;

/// Longest address a request entry shows, in UTF-16 code units. The whole
/// address (at most [fetchMaxUrlLength]) is redacted before it is cut.
const int maxRequestLogAddressChars = 1000;

/// Longest explanation of a failure in a request entry, in UTF-16 code units.
const int maxRequestLogDetailChars = 300;

/// Longest short text of a request entry (method, content type).
const int maxRequestLogWordChars = 100;

/// Most parameter names an entry of an audiobook or text file lists.
const int maxRequestLogParamNames = 20;

/// Longest parameter name such an entry shows; a longer one may itself be a
/// key and is left out.
const int maxRequestLogParamNameChars = 32;

/// A parameter name with this many digits may itself be a key and is left
/// out.
const int requestLogParamNameDigits = 4;

/// How long the detailed request log of a plugin stays on: 24 hours
/// (log-plugin-requests spec, "Detailed request log").
const Duration requestLogDetailDuration = Duration(hours: 24);

/// Longest beginning of a text body a detailed entry shows: 2,000 characters
/// (log-plugin-requests spec, "Detailed request log").
const int maxRequestLogBodyChars = 2000;

/// The beginning of a body that is redacted before it is cut to
/// [maxRequestLogBodyChars], in characters: long enough that hiding secrets
/// in it rarely leaves less than that to show.
const int requestLogBodyWindowChars = 8000;

/// The bytes of an answer kept in memory for [requestLogBodyWindowChars]: a
/// character is at most four.
const int requestLogBodyWindowBytes = 4 * requestLogBodyWindowChars;

/// Largest request body that is checked for secrets as a whole (32 KB). With
/// a larger one a detailed entry shows no body at all.
const int maxRequestLogRequestBodyBytes = 32 * 1024;

/// Most headers a detailed entry shows each way.
const int maxRequestLogHeaders = 40;

/// Longest `fields` JSON of a request entry (32 KB of characters). A detailed
/// entry over it loses its bodies, then its headers.
const int maxRequestLogFieldsChars = 32 * 1024;

/// Default number of entries a log query or watch returns.
const int logQueryDefaultLimit = 100;

/// Longest plugin error message kept in a `PluginReportedError`, in UTF-16
/// code units (plugin-host-api spec, "Plugin message is not trusted as
/// markup": "truncated to 200 characters").
const int maxPluginErrorMessageChars = 200;

/// Largest `retryAfterSeconds` honoured from a plugin's `rate-limited`
/// error: 1 hour. The spec sets no number; a larger value is clamped so a
/// plugin cannot shut one of its entry points out for days by mistake.
const int maxPluginRetryAfterSeconds = 3600;

/// Longest `preparing.provider` the host keeps from a still-preparing
/// `getDownload` answer (host API 1.2), in UTF-16 code units after trimming
/// (add-librivox-debrid design D15). A longer one is dropped, never cut: the
/// label must also equal one of the plugin's own manifest option labels.
const int maxPreparingProviderChars = 40;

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

/// Longest parameter or header name kept (its end) when redaction normalises
/// it for matching, in UTF-16 code units.
const int redactionNormalisedNameChars = 128;

/// Most characters scanned backwards from `=` for a parameter name.
const int redactionParamNameScanChars = 128;

/// Most characters scanned after `://` for the userinfo of a URL.
const int redactionUserinfoScanChars = 1024;

/// Longest cookie name accepted when redaction reads a `Set-Cookie` line.
const int redactionCookieNameMaxChars = 256;

/// Longest `Expires` value accepted when redaction reads a `Set-Cookie` line.
const int redactionCookieExpiresMaxChars = 40;

/// Most digits of a `Max-Age` value accepted when redaction reads a
/// `Set-Cookie` line.
const int redactionCookieMaxAgeMaxDigits = 12;

/// Longest `Domain` value accepted when redaction reads a `Set-Cookie` line
/// (the DNS name limit).
const int redactionCookieDomainMaxChars = 253;

/// Longest `Path` value accepted when redaction reads a `Set-Cookie` line.
const int redactionCookiePathMaxChars = 1024;

/// Most string leaves of a JSON secret that are registered for redaction.
const int redactionMaxJsonLeaves = 32;

/// Deepest nesting walked when registering the string leaves of a JSON secret.
const int redactionMaxJsonLeafDepth = 16;

/// Most characters of a JSON key scanned when redaction looks for quoted
/// names.
const int redactionJsonNameScanChars = 64;

/// A secret text longer than this many times [maxRedactedSecretChars] is not
/// parsed as JSON for its string leaves.
const int redactionJsonSecretFactor = 16;

// ==========================================================================
// Package and archive
// ==========================================================================
// The plugin archive and unpacked package (plugin-package spec, "Package
// layout" and "Unpacked form size limits"). The manifest size limit lives
// in `golpo_core` and is re-exported at the top of this file.

/// Largest total uncompressed size of a plugin package: 5 MB (plugin-package
/// spec, "Package layout"). Also the budget of an unpacked package (spec,
/// "Unpacked form size limits"). A streamed package download (design D14)
/// carries an archive, so it is bounded by [maxArchiveBytes].
const int maxPackageBytes = 5 * 1024 * 1024;

/// Largest detached `signature` file. The spec sets no number; the file is a
/// small JSON object (`keyId`, `alg`, `sig`, design D9), so 16 KB is generous
/// and keeps a hostile package from using it as filler.
const int maxSignatureBytes = 16 * 1024;

/// Largest archive container accepted, compressed: the 5 MB content budget
/// plus 64 KB for zip headers. Anything larger cannot hold a valid package
/// (stored entries are never smaller than their content) and is refused
/// before it is parsed.
const int maxArchiveBytes = maxPackageBytes + 64 * 1024;

/// Most redirects the package fetcher follows for one download: 5
/// (plugin-management spec, "Package downloads follow secure redirects").
/// A sixth redirect response refuses the download. The streamed body's
/// budget is [maxArchiveBytes], the limit the archive reader applies to
/// every other source.
const int packageMaxRedirects = 5;

/// Largest repository release document the resolver reads: 256 KB (design
/// D14). A release lists its assets with a few hundred bytes each; a larger
/// answer is not read and the lookup counts as unavailable.
const int releaseDocumentMaxBytes = 256 * 1024;

/// Seconds between two scheduled update checks of one plugin: one day
/// (plugin-management spec, "Updates for plugins installed from a link"; design
/// D14). A check the user starts by hand ignores it.
const int updateCheckIntervalSeconds = 24 * 60 * 60;

/// Longest `ETag` or `Last-Modified` value kept to make the next update
/// check conditional. A longer value is dropped and the next check is
/// unconditional.
const int updateValidatorMaxChars = 256;

/// Most entries a package archive may list. A valid package has at most 4
/// (manifest, bundle, icon, signature); a few more are parsed so the error
/// can name the unexpected entry, and anything beyond this is refused before
/// the central directory is read.
const int maxArchiveEntries = 16;

/// Longest entry name accepted, in bytes.
const int maxEntryNameBytes = 255;

/// Longest bundle or icon file name a manifest may give for an archive.
const int maxPackageFileNameLength = 100;

/// Bytes of an entry read to detect its kind by magic bytes (tar, icon type,
/// native binaries).
const int archiveHeadBytes = 512;

/// Bytes of an entry name quoted in an unsafe-entry diagnostic.
const int archiveDiagnosticNameBytes = 32;

/// Input slice fed to the inflater at a time, in bytes. Deflate expands at most
/// about 1032:1, so the budget check runs at least once per output chunk.
const int archiveInflateInputSliceBytes = 16 * 1024;

// ==========================================================================
// Icon
// ==========================================================================
// The optional plugin icon (plugin-package spec, "Package layout").

/// Largest icon: 256 KB (spec, "Package layout").
const int maxIconBytes = 256 * 1024;

// ==========================================================================
// Gateway
// ==========================================================================
// `PluginGateway`, progress sync and the account service (plugin-host-api
// spec, design D6).

/// Longest search text, author or narrator the app may pass to a plugin
/// (`PluginGateway.search`, task 4.4): 256 characters. The spec sets no
/// number; it matches the longest opaque id so one bound covers every string
/// argument.
const int maxGatewayQueryChars = 256;

/// Longest title of a metadata lookup: the contract's own title limit (300)
/// bounds what the app sends as it bounds what a plugin returns.
const int maxGatewayMetadataTitleChars = 300;

/// Longest author name of a metadata lookup (the contract's person limit).
const int maxGatewayMetadataPersonChars = 200;

/// How long the gateway keeps an entry point shut after a `rate-limited`
/// answer that gave no `retryAfterSeconds` (every entry point, task 4.9). The spec sets no number; one minute matches
/// "Try again in a minute" and the progress sync's own default.
const Duration gatewayDefaultBackoff = Duration(seconds: 60);

/// Longest plugin name, in UTF-16 code units, that a user message shows to
/// attribute a plugin's error (task 4.9). The plugin's name is plugin
/// supplied text; the spec sets no number, 60 keeps one line readable.
const int maxAttributedNameChars = 60;

/// Default wait after a `rate-limited` answer to a progress pull or push
/// without `retryAfterSeconds`; the same value as [gatewayDefaultBackoff].
const Duration progressSyncDefaultBackoff = gatewayDefaultBackoff;

/// Rounds of pulling when the plugin keeps returning full pages.
const int progressSyncMaxPullRounds = 20;

/// Most calls `PluginGateway.freshTextDownload` makes to get a descriptor
/// that does not need a refresh. A plugin whose descriptors are always
/// expired (or a device clock far ahead of the plugin's) would otherwise be
/// called forever.
const int maxTextDescriptorRefreshAttempts = 3;

/// How many issue paths a dropped-items log entry lists.
const int gatewayLoggedIssuePaths = 5;

/// Most downloads (plugin, entry point, id) whose `rate-limited` preparing
/// wait the gateway remembers having logged (add-librivox-debrid task 6.2).
/// A wait is logged once per download until another outcome ends it; past
/// this many open waits the oldest is forgotten (it may then be logged once
/// more), so the memory stays bounded.
const int maxGatewayLoggedWaits = 64;

/// Shortest interval at which `PluginAccountService` re-asks a plugin for the
/// account summary.
const Duration accountMinRefreshInterval = Duration(minutes: 1);

// ==========================================================================
// Spend confirmation
// ==========================================================================
// The one-shot confirmation that authorises an `acquire` that may spend
// credit (design D8).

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

// ==========================================================================
// Credit ledger
// ==========================================================================
// Credit balance monitoring around `acquire` (design D16, task 4.22).

/// How long a confirmed spend that the balance did not (fully) show right
/// after its `acquire` may still explain a later drop (a store that bills
/// late): 1 hour. D16 sets no number. Longer would let an unused
/// confirmation hide an unconfirmed spend of up to the same amount for
/// longer; shorter would suspend a plugin whose store bills a few minutes
/// late.
const Duration creditLateBillingWindow = Duration(hours: 1);

/// Most credit alerts kept per plugin; the oldest go first. Each alert
/// suspends the plugin until the user turns it back on, so this only bounds
/// storage.
const int maxCreditAlertsPerPlugin = 20;

// ==========================================================================
// Sign-in
// ==========================================================================
// `host.auth.openSignIn` and its sheet (design D7, task 4.8). How long a
// sheet may stay open is [pluginUserWaitCap].

/// Longest sign-in start URL a plugin may pass, in characters. The spec sets
/// no number; a login URL with an OAuth query (client id, redirect, scope,
/// state, PKCE challenge) is well under 2 KiB.
const int signInMaxUrlChars = 4096;

/// Longest callback URL (with its query and fragment) the sheet hands back,
/// in characters: the `host.fetch` URL limit. A longer callback does not
/// complete the sheet (the navigation is refused, the user can cancel).
const int signInMaxCallbackUrlChars = fetchMaxUrlLength;

/// Most cookie names one `openSignIn` may ask to capture. The spec sets no
/// number; a store session needs a handful.
const int signInMaxCookieNames = 16;

/// Longest cookie name a plugin may ask to capture, in characters (the
/// longest name redaction reads).
const int signInMaxCookieNameChars = redactionCookieNameMaxChars;

/// Most cookies one sign-in returns: one per requested name and sign-in
/// domain, bounded again here so a misbehaving presenter cannot return
/// more.
const int signInMaxCapturedCookies = 64;

// ==========================================================================
// Installer, trust and revocation
// ==========================================================================
// Install, removal, bundled index, key pinning, rotation and revocation
// (design D9, D13, D14).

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

/// Extra time on top of the call deadline that `PluginRemover` waits for a
/// remote sign-out (queueing behind a running call included).
const Duration removeSignOutGrace = Duration(seconds: 5);

/// Largest bundled-plugin index file (`assets/bundled/index.json`) the host
/// parses (task 5.5).
const int maxBundledIndexBytes = 64 * 1024;

/// Most packages a bundled-plugin index may list (task 5.5).
const int maxBundledPlugins = 64;

/// Longest plugin name in a bundled-plugin index, in characters (the manifest
/// limit; open-store-plugins design D3).
const int maxBundledNameChars = ManifestLimits.nameMaxLength;

/// Longest plugin description in a bundled-plugin index, in characters (the
/// manifest limit; open-store-plugins design D3).
const int maxBundledDescriptionChars = ManifestLimits.descriptionMaxLength;

/// Largest accepted first-party key file, in bytes.
const int maxFirstPartyKeysBytes = 4 * 1024;

/// Most keys the first-party key file may list.
const int maxFirstPartyKeys = 4;

/// Largest accepted key-rotation statement file, in bytes.
const int maxRotationStatementBytes = 4 * 1024;

/// Most key-rotation statements one package may chain.
const int maxRotationChainLength = 8;

/// Largest accepted rotation statement `sequence`.
const int maxRotationSequence = 0x7fffffff;

/// Most keys a pin remembers as retired; a pin with this many cannot rotate
/// again (the plugin must be removed and installed afresh).
const int maxRetiredKeys = 64;

/// Largest accepted revocation list file, in bytes.
const int maxRevocationListBytes = 256 * 1024;

/// Most entries of all kinds together in a revocation list.
const int maxRevocationEntries = 4096;

/// Most versions one plugin entry of a revocation list may list.
const int maxRevokedVersionsPerPlugin = 64;

/// Longest accepted revocation `reason`, in characters (Unicode code points).
const int maxRevocationReasonLength = 200;

/// Largest accepted revocation list `sequence`.
const int maxRevocationSequence = 0x7fffffff;

/// Nesting of the revocation list format: file, list, entry array, entry,
/// versions.
const int maxRevocationListDepth = 5;

// ==========================================================================
// Development hosts (add-reference-plugins design D9)
// ==========================================================================

/// Development hosts (add-reference-plugins design D9; task 4.14): on only
/// in development builds that talk to the local mock store, never in any
/// store, release or open release build. A compile-time constant read from
/// the build define `GOLPO_DEV_HOSTS` (`--dart-define=GOLPO_DEV_HOSTS=true`),
/// never by a setting: with it false (the default) the
/// development code of `services/dev_hosts.dart` is unreachable and
/// tree-shaken, so the development CA, the name list and the address
/// exemption are absent from the build. See
/// `doc/trust-and-policy.md`, "Development hosts".
const bool golpoDevHosts = bool.fromEnvironment('GOLPO_DEV_HOSTS');

/// With [golpoDevHosts]: the one address the development names may resolve
/// to although it is not public (`--dart-define=GOLPO_DEV_HOST_ADDRESS=...`,
/// for example `10.0.2.2` on the Android emulator, `127.0.0.1` on the iOS
/// simulator, or the Mac's Wi-Fi address such as `192.168.1.20` for a
/// tablet). It must be a loopback or private (RFC 1918, RFC 4193) address
/// literal; anything else, or nothing, exempts no address. Read only by
/// `services/dev_hosts.dart`.
const String golpoDevHostAddress = String.fromEnvironment(
  'GOLPO_DEV_HOST_ADDRESS',
);

/// With [golpoDevHosts]: the development CA certificate, PEM (the public
/// `tools/mock-store/pki/ca.pem` that `gen.sh` writes on each developer's
/// machine; never its key), passed on one line (a define cannot carry line
/// breaks through the flutter tool) as
/// `--dart-define=GOLPO_DEV_CA_PEM="$(tr '\n' ' ' < tools/mock-store/pki/ca.pem)"`
/// (`make build-android-dev` does this); `normalizeDevCaPem` re-wraps it.
/// The CA is generated per machine and git-ignored, so it cannot be a
/// committed asset. It is trusted only for the development names. Read
/// only by `services/dev_hosts.dart`.
const String golpoDevCaPem = String.fromEnvironment('GOLPO_DEV_CA_PEM');

/// With [golpoDevHosts]: fixtures mode
/// (`--dart-define=GOLPO_DEV_FIXTURES=true`), where the mock store also
/// answers for the recorded LibriVox and archive.org names, which join the
/// development name list. Without [golpoDevHosts] it has no effect.
const bool golpoDevFixtures = bool.fromEnvironment('GOLPO_DEV_FIXTURES');

// ==========================================================================
// Import-time enrichment (design W10)
// ==========================================================================

/// The confidence at or above which the host applies a metadata candidate on
/// its own after an import, filling only what the book lacks (design W10,
/// spec "Import-time metadata enrichment"). With the reference plugins an
/// ISBN match is 1 and a text match at most 0.95, so 0.8 needs a near-exact
/// title and an agreeing author.
const double metadataAutoApplyConfidence = 0.8;

/// How far the length of a metadata candidate may be from the length of the
/// audio, in percent of the audio, for the host to take it for the same
/// recording and fill narrators, publisher, release date and the like from it
/// without asking (complete-book-details design D3).
const int metadataLengthTolerancePercent = 2;

/// Largest cover image the host downloads for a confident enrichment match:
/// 5 MB, counted after decompression (design W11, task 8.8). A declared
/// `Content-Length` above it fails before the body is read; a longer body
/// is cut off there. Either way the book keeps no cover.
const int enrichmentCoverMaxBytes = 5 * 1024 * 1024;

/// Overall time for one enrichment cover download, from the first DNS
/// lookup to the last body byte: 15 seconds (design W11, task 8.8). Expiry
/// aborts the request and the book keeps no cover.
const Duration enrichmentCoverTimeout = Duration(seconds: 15);

/// Limits of the search result covers (add-search-and-downloads, "Result
/// rows and covers"). They bind the app only, no plugin sees them, so they
/// are not part of the plugin-facing table that the SDK mirrors.
abstract final class SearchCoverLimits {
  /// Largest cover image the host downloads for a result row: 2 MB, counted
  /// after decompression. A larger cover shows the placeholder.
  static const int maxBytes = 2 * 1024 * 1024;
}

/// Limits of a sample the host downloads itself, for a plugin that may
/// contact any website (allow-any-host design D7). App-only, like
/// [SearchCoverLimits].
abstract final class SampleLimits {
  /// Largest sample, counted after decompression: 20 MB.
  static const int maxBytes = 20 * 1024 * 1024;

  /// Longest download of a sample, from the first name lookup to the last
  /// byte.
  static const Duration timeout = Duration(seconds: 60);
}

/// Limits of the plugin detail screen's acquisition history (add-search-and-
/// downloads, task 2.12). App-only, like [SearchCoverLimits].
abstract final class AcquisitionHistoryLimits {
  /// Most recent records listed on the detail screen; older ones stay in the
  /// store and under Settings (task 2.16).
  static const int maxListedRecords = 20;

  /// Most recent records listed on Settings > Acquisition history (task
  /// 2.16); older ones stay in the store.
  static const int maxListedInSettings = 200;

  /// Longest title or error code shown in one record sentence; longer text is
  /// cut and ends with an ellipsis.
  static const int maxShownTitleChars = 200;
  static const int maxShownCodeChars = 40;
}

/// Limits of what the address of "Report a problem with this plugin" holds of
/// a plugin's name and version (open-store-plugins design D15). App-only, like
/// [SearchCoverLimits].
///
/// The character limits count what a person sees (an emoji is one). The
/// encoded limits count the text as it stands in the address, percent-escapes
/// included, and keep the whole address below the longest one the app opens
/// (`CompanionTextLimits.maxExternalUrlChars`) even for characters built from
/// many code points.
abstract final class PluginReportLimits {
  /// Longest name, in visible characters: what a manifest allows.
  static const int maxNameCharacters = ManifestLimits.nameMaxLength;

  /// Longest name in its percent-encoded form.
  static const int maxNameEncodedChars = 720;

  /// Longest version, in visible characters.
  static const int maxVersionCharacters = 32;

  /// Longest version in its percent-encoded form.
  static const int maxVersionEncodedChars = 96;
}
