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

/// Most array items in such a value: 5,000 array elements (holes included)
/// summed over the whole value (spec: "5,000 array items"); object
/// properties do not count and are bounded by [maxPluginValueBytes]. Must
/// equal `GOLPO_QJS_MAX_VALUE_ITEMS`.
const int maxPluginValueItems = 5000;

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
