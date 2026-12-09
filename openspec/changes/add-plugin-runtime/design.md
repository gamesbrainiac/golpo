# Design

## Context

See proposal.md (Why). The foundation (`bootstrap-foundation`) provides the monorepo, the podman toolchain, the app shell with a Settings tab, the BDD harness and CI. `add-library` and `add-playback` provide the library database (Drift) and the audio engine; this change touches them only at two seams: progress-sync reads positions for books whose source is a plugin, and the sandbox must be proven not to disturb playback.

Hard constraints from the project context: plugins are a manifest plus one JavaScript bundle run in embedded QuickJS; no native code is ever downloaded; plugins never touch files or the library; spending is host-confirmed; no DRM circumvention. Requirements live in `specs/plugin-package`, `specs/plugin-sandbox`, `specs/plugin-host-api` and `specs/plugin-management`; this document only explains how.

Code placement:

| Area | Location |
| --- | --- |
| Manifest, descriptors, errors, trust, allowlist matching, canonical JSON, version negotiation (pure Dart) | `packages/golpo_core/lib/src/plugins/` |
| QuickJS sources (vendored), C shim, FFI bindings, worker isolates, host services, installer, trust and revocation list | `packages/golpo_plugin_host/` (`native/`, `hook/`, `lib/src/{runtime,bridge,services,install,trust,gateway}/`) |
| Screens: plugin list, detail, add, consent, permission diff, sign-in sheet, spend confirmation, log viewer | `app/lib/features/plugins/` |
| Gherkin | `features/plugin-package/`, `features/plugin-sandbox/`, `features/plugin-host-api/`, `features/plugin-management/` |
| Hostile and conformance test plugins | `packages/golpo_plugin_host/test/fixtures/` |
| Test keys, package fixtures and shared JSON vectors | `tools/plugin-fixtures/` |

## Goals / Non-Goals

**Goals:**
- Every security property in the specs is enforced in Dart or C outside the plugin's JavaScript heap, so a plugin cannot patch its way around it.
- A plugin can be killed at any instant without leaking state into the next call or another plugin.
- The host API is small, versioned and JSON-only so `packages/plugin_sdk/` (later change) can type it mechanically.
- The whole runtime is testable headless with `dart test` on the CI host, not only on devices.

**Non-Goals:**
- Out-of-process isolation (separate OS process per plugin). Discussed under Risks.
- JIT or WebAssembly in plugins. QuickJS is an interpreter; no `WebAssembly` global is exposed.
- Plugin-rendered UI, plugin-to-plugin calls, background execution while the app is suspended (progress sync runs only while the app is active or in the host's own background task window).
- Writing files, resuming downloads, or decrypting media; the download manager in `add-search-and-downloads` consumes descriptors defined here, including text descriptors from `getTextDownload`.

## Decisions

### D1. QuickJS-ng via a thin, owned FFI shim, built with Dart build hooks

We vendor a pinned release of **quickjs-ng** into `packages/golpo_plugin_host/native/quickjs/`, add a ~400 line C shim (`native/golpo_qjs.c`) that exposes only what the host needs (create/free runtime and context, set memory and stack limits, install interrupt handler, evaluate a bundle as a script, call an exported function with a JSON argument, run pending jobs, resolve/reject a host promise, serialise a value to JSON under limits), and generate Dart bindings with `ffigen`. The library is compiled for Android (arm64, armv7, x86_64), iOS (device, simulator) and the CI host by `packages/golpo_plugin_host/hook/build.dart` using `native_toolchain_c`.

- The shim never links `quickjs-libc` (`std`/`os` modules), never registers a module loader, and removes `WebAssembly`, `Atomics`/`SharedArrayBuffer` and `FinalizationRegistry`/`WeakRef` (timing and GC side channels) from the global object before plugin code runs.
- Alternatives considered:
  - `flutter_js`: uses JavaScriptCore on iOS and QuickJS on Android, so limits and semantics differ per platform and JSC exposes no per-context memory limit or interrupt handler we control. Rejected.
  - Existing community QuickJS FFI packages: broad surfaces (std modules, timers), uneven maintenance, no structural serializer. We would audit them anyway; owning 400 lines is cheaper than auditing thousands. Rejected.
  - A hidden WebView as the JS engine: no memory/CPU limits, shares a web process, exposes `fetch`/`XMLHttpRequest` ambiently, must live on the UI side. Rejected.
  - Bellard's original QuickJS: viable, but quickjs-ng has a more active security fix cadence and CMake/CI hygiene. Kept as fallback because the shim targets the shared C API.
  - Flutter `ffiPlugin` template (CMake + podspec) instead of build hooks: kept as the fallback if the pinned Flutter's build-hook support regresses; the shim and bindings are identical either way.

### D2. One worker isolate per loaded plugin; host services stay on the main isolate

Each loaded plugin gets a dedicated Dart isolate (`lib/src/runtime/plugin_worker.dart`) that owns exactly one QuickJS runtime. FFI calls into QuickJS block their isolate's thread, so isolating per plugin guarantees that one runaway plugin cannot delay another plugin, the UI isolate or the audio isolate (spec: off-UI execution, concurrency). Host services (HTTP, keychain, Drift, web view) run on the main isolate in `lib/src/services/`, because the web view and platform channels belong there and because it keeps enforcement code out of the isolate that runs untrusted code. At most 6 runtimes are loaded at once; least-recently-used idle runtimes are unloaded first.

- Alternatives: a single shared worker isolate for all plugins (one runaway blocks all; rejected); a pool with work stealing (QuickJS runtimes are not thread-safe to migrate; rejected); `compute()` per call (re-evaluates the bundle every call, loses in-memory state, slow; rejected).

### D3. Message protocol: JSON request/response with promise bridging

Main isolate and worker exchange JSON messages over `SendPort`s, each `{ "t": type, "id": n, ... }`:

| Direction | Type | Meaning |
| --- | --- | --- |
| main → worker | `load` | bundle bytes, expected SHA-256, granted host members, limits |
| main → worker | `call` | call id, entry point, JSON args, deadlines |
| worker → main | `host` | host request id, call id, member (`fetch`, `storage.get`, ...), JSON args |
| main → worker | `hostResult` / `hostError` | resolves or rejects the pending JS promise |
| worker → main | `result` / `error` | call outcome, already serialised and size-checked |
| main → worker | `cancel` | call id; worker sets interrupt flag and rejects all pending host promises |
| worker → main | `log` | structured log entry (redacted on main before storage) |

Promise bridging: each `host.*` member is a C function that allocates a promise capability with `JS_NewPromiseCapability`, stores the resolving functions in a table keyed by request id, posts a `host` message and returns the promise. The worker loop calls the entry point, then pumps `JS_ExecutePendingJob` until the job queue is empty; if the entry promise is still pending it awaits the next port message, resolves the matching capability, and pumps again. The call completes when the entry promise settles. Arguments into JS are created from JSON with `JS_ParseJSON` on a pristine, non-plugin-reachable copy of the JSON object.

Results out of JS use the shim's **structural serializer**, not `JSON.stringify`, because `JSON.stringify` invokes getters and `toJSON` (plugin code) during conversion. The serializer walks own enumerable data properties via property descriptors, rejects accessors, proxies, functions, symbols, BigInt, non-finite numbers and cycles, and enforces the size, depth and item limits while walking so oversized output is never materialised.

- Alternatives: binary protocol (MessagePack/protobuf) — marginal speed gain, harder to log and fuzz, JSON is already the plugin data model; synchronous host calls blocking the worker until the main isolate answers — simpler JS but serialises all I/O and makes cancellation unsafe. Rejected.

### D4. Limits: interrupt handler + shared flag + memory limit + watchdog

- **Memory**: `JS_SetMemoryLimit` (64 MB default) and `JS_SetMaxStackSize` (512 KB, below the worker thread's native stack) give clean JS exceptions instead of native crashes.
- **CPU**: the shim's interrupt handler (called by QuickJS every few thousand bytecodes) reads a per-runtime native struct holding an atomic `cancel` flag and the call's CPU budget. The worker accumulates monotonic time only while inside `JS_Call`/`JS_ExecutePendingJob`, so time spent awaiting host services is not charged.
- **Wall clock**: a watchdog on the main isolate (`lib/src/runtime/watchdog.dart`) owns per-call deadlines. On expiry it writes the cancel flag through a pointer to the same native struct (native memory is shared across isolates), aborts the call's pending host operations, and fails the call. If the worker has not acknowledged within 2 seconds (stuck in native code such as a pathological regular expression), the worker isolate is abandoned: it is killed, never reused, and a fresh isolate is spawned for later calls; the abandoned runtime frees itself when its thread returns. quickjs-ng's regular-expression engine also polls the interrupt handler, which keeps this path rare.
- **After any limit fault** the runtime is freed and recreated before the next call; we never resume a runtime that was interrupted mid-mutation.
- **Output**: enforced by the structural serializer (D3) and, for host-service arguments, by the same serializer before a `host` message is posted.
- Alternatives: counting instructions by instrumenting bytecode (needs interpreter patches; rejected); OS signals/thread kill (unsafe in a shared process; rejected); relying only on `Isolate.kill` (cannot interrupt an FFI call; insufficient alone).

### D5. Network policy is enforced in Dart, below the plugin

`host.fetch` is implemented in `lib/src/services/fetch/` on `dart:io` `HttpClient` with `followRedirects = false` and a custom `connectionFactory`:

1. Parse the URL; require `https`; match the host against the plugin's allowlist with `golpo_core`'s `DomainAllowlist` (exact or single-label wildcard; matched on IDNA-normalised, lowercase host names).
2. Resolve DNS in Dart; reject loopback, private (RFC 1918, RFC 4193), link-local, CGNAT, multicast and unspecified addresses, after unwrapping IPv4-mapped and IPv4-compatible IPv6 (`::ffff:0:0/96`, `::/96`) and the NAT64 prefixes (`64:ff9b::/96`, `64:ff9b:1::/48`) to the embedded IPv4 address; connect a `SecureSocket` to the vetted IP with the original host name for SNI and certificate validation (prevents DNS rebinding between check and connect).
3. Strip forbidden headers; pass a plugin-set `User-Agent` through when it is at most 256 printable ASCII characters, otherwise send `Golpo/<version> (plugin <id>)`; attach cookies from the plugin's own jar (`plugin_cookies` Drift table keyed by plugin id).
4. Stream the body with a byte counter and timeout; abort at the limit.
5. For 3xx, repeat steps 1–4 for the `Location` target, up to 5 hops. When the target host differs from the previous hop, drop `Authorization`, `Proxy-Authorization` and caller-set `Cookie` headers before sending.

Download descriptor URLs are validated with the same matcher before hand-off, so the download manager never fetches an off-allowlist URL on a plugin's behalf. Manifest validation uses a pinned Public Suffix List snapshot in `golpo_core` to reject wildcards on public suffixes.

- Alternative: a JS `fetch` polyfill that checks the allowlist inside QuickJS — the plugin can overwrite or bypass anything in its own heap. Rejected. Alternative: OS-level per-app network policy — not available per plugin on iOS or Android. Rejected.

### D6. Storage and secrets

- Key-value storage, settings, cookies, logs and install records are Drift tables in the app database (`plugin_installs`, `plugin_kv`, `plugin_settings`, `plugin_cookies`, `plugin_logs`), every row keyed by plugin id; the plugin id used is always the one from the verified manifest, never a value supplied at call time.
- Secure storage uses `flutter_secure_storage` with keys `golpo.plugin.<id>.<key>`; on iOS with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (not synced, not in backups), on Android with Keystore-backed encryption and `allowBackup` exclusions for the plugin prefs file. Content keys for downloaded books are stored under `golpo.book.<bookId>.key`, owned by the host, not the plugin namespace, so they survive plugin removal for already-downloaded books.
- Bundles are stored under the app-support directory `plugins/<id>/<version>/`, excluded from iCloud/Auto Backup, and re-hashed on every load.

### D7. Sign-in: system auth session by default, isolated web view only when cookies are needed

`host.auth.openSignIn` uses the system authentication session (ASWebAuthenticationSession on iOS, Custom Tabs on Android, via `flutter_web_auth_2`) when `captureCookies` is empty: the page runs in the system browser, the app can't see it at all, and only the callback URL comes back. When a plugin asks for named cookies (needed by Audible-style stores that hand out session cookies), the host opens an in-app web view (`flutter_inappwebview`) with a non-persistent, per-sign-in data store, no JavaScript channels or user scripts, a visible read-only domain bar, and a navigation delegate that intercepts `callbackPrefix`; after completion it reads only the requested cookie names for allowlisted domains and destroys the data store. Implemented in `app/lib/features/plugins/sign_in/`, called from `golpo_plugin_host` through an injected `SignInPresenter` interface so the host package stays testable without Flutter UI.

- **Gating**: `host.auth` is installed only for plugins declaring `account`. The sheet may open only a URL on the manifest's `permissions.signIn` hosts (each also on the network allowlist), cookie capture is limited to those hosts, and the consent screen lists them. Any account plugin may capture named cookies (owner decision).
- **Callback address**: `host.auth.callbackUrl` is `golpo-plugin://callback/<pluginId>` in the store flavour and `golpo-open-plugin://callback/<pluginId>` in the open flavour (from `GOLPO_FLAVOUR`, see add-open-distribution D1). Each flavour registers only its own scheme on Android and iOS, so two installed flavours never receive each other's codes; the plugin id in the path binds a callback to the sheet that started it. Plugins no longer pass a `callbackPrefix`.
- **Unverified account plugins**: before each sign-in sheet opens, a host-owned warning names the plugin and sign-in domain and needs "Continue to sign in"; no setting skips it.
- **Time**: the sign-in service tells the watchdog (D4) when a sheet is waiting for the user; the call's wall-clock deadline is paused until the sheet closes, and the sheet closes itself after 15 minutes.
- **Development builds**: when `GOLPO_DEV_HOSTS` is on (add-reference-plugins D9), Android always uses the in-app web view, whose trust follows the app's debug network security config; iOS uses the system session against a simulator that trusts the development CA.

### D8. Spending is a host type, not a plugin call

`PluginGateway.acquire` (in `lib/src/gateway/`) requires a `SpendConfirmation` value whose constructor is library-private to the confirmation controller in `app/lib/features/plugins/confirm/`. The controller renders the title, plugin name, trust badge and cost from the most recent `getDetails` (never from free text in the acquire call), records the user's tap, and mints a single-use random token that is passed to the plugin as the third argument, `acquire(id, method, { confirmationToken })`, for use as an idempotency key. Tokens are consumed on first use; a retry builds a new confirmation. This makes "no acquire without confirmation" a compile-time property of the host code, checked by a test that greps for other constructors.

### D9. Signature, trust, key distribution and revocation

- **Format**: a package is a zip (`.golpo`) containing `manifest.json`, the bundle, optional icon, and `signature` (JSON: `{ keyId, alg: "ed25519", sig }`). The signature covers the RFC 8785 (JCS) canonical form of the manifest, which embeds `bundle.sha256` and `icon.sha256`. Ed25519 and SHA-256 come from `package:cryptography` (audited pure-Dart implementation with platform acceleration).
- **Keys (v1)**: the owner holds the **first-party plugin key** offline. First-party packages are signed only in a manual, owner-started workflow (add-reference-plugins D5). The app ships the first-party public key in `packages/golpo_plugin_host/assets/trust/`. There is no registry key and no root hierarchy in v1 (deferred, D18).
- **Trust**: first-party key → `first-party`; any other key or no signature → `unverified`. Signed unverified plugins still have their key pinned.
- **Pinning and same-id installs**: the first install pins `(pluginId → keyId | unsigned)`. Any later package with that id, from any source (app update, link update, file, manifest), goes through the update path: it must be signed by the pinned key or by a new key with a rotation statement signed by the pinned key; an unsigned package never replaces a signed one; downgrades are refused. Unsigned-to-unsigned updates are full unverified re-consent (D14). Data is never inherited by a fresh install under an existing id.
- **Signature fetch**: for unpacked sources (D15), only not-found (404, 410, absent release asset) means unsigned; any other failure is `package.signature-unavailable`.
- **Revocation (v1)**: `assets/trust/revoked.json`, signed by the first-party key, lists revoked package hashes and key ids with reasons and a monotonically increasing `sequence`; it ships with each app release. The host applies it at launch, persists applied revocations so they hold offline, and refuses a list with a lower sequence than the last applied.
- Alternatives: X.509/PKI code signing (heavy, poor fit for small JS bundles, revocation via CRL/OCSP is worse offline); Sigstore/transparency logs (good future addition for publisher accountability, needs network at verification time; deferred); platform app-store signing (not applicable to downloaded plugins).

### D10. App Store-safe mode is a compile-time constant

`GOLPO_STORE_SAFE` is read via `bool.fromEnvironment` into a `const` in `packages/golpo_plugin_host/lib/src/policy.dart`, so tree shaking removes the sideload code paths from store builds and nothing remote can flip it. The store flavour (`make build-<platform>-store`, add-open-distribution D1) sets it to `true` and can install only the bundled plugins; the open flavour (`make build-<platform>-open`, APK on GitHub Releases and IPA through AltStore) sets it to `false`. The same file holds every runtime limit (D17).

### D11. App Store and Google Play policy considerations

- **Apple**: the Developer Program License Agreement permits downloaded interpreted code only if it does not change the app's primary purpose, does not create a store or storefront for other code, and does not bypass OS signing or sandboxing; App Review Guideline 2.5.2 forbids downloading code that changes features, and Guideline 4.7 sets conditions for plug-in style software not embedded in the binary. Our position: plugins only implement the advertised purpose (finding and downloading audiobooks and their free companion ebooks) through a fixed host API that adds no new device capabilities; in safe mode the only plugins are the bundled first-party ones, reviewed as part of the binary, with no in-app sideloading and no plugin directory. Money purchases are not supported at all (credits only), which keeps the plugin API clear of Guideline 3.1 in-app purchase rules.
- **Google Play**: the Device and Network Abuse policy forbids downloading executable code from outside Play but explicitly allows code running in a virtual machine or interpreter with only indirect access to Android APIs; QuickJS with our host API qualifies. Play builds still use safe mode to keep review predictable.
- Rules are re-checked against the current guideline text before each store submission (task 5.12 documents the checklist).

### D12. Threat model

| # | Malicious plugin goal | Mitigations | Residual risk |
| --- | --- | --- | --- |
| T1 | Exfiltrate tokens or personal data to an attacker server | Dart-enforced HTTPS allowlist (D5), domains shown at consent and on detail screen, permission-diff on update, no access to library or other plugins | Exfiltration to a domain the plugin legitimately declared; mitigated by review for verified publishers and revocation |
| T2 | Steal credentials typed during sign-in | `host.auth` only with `account`; sheet limited to declared sign-in domains listed at consent; system auth session or isolated web view with no script injection (D7); only callback URL and named cookies returned; per-flavour, per-plugin callback address; unverified account warning at install and at every sign-in | A plugin pointing sign-in at its own phishing page on its declared sign-in domain; domain bar and warnings shown |
| T3 | Read another plugin's tokens, storage or cookies | Separate runtimes (D2), namespaces keyed by verified manifest id (D6), per-plugin cookie jar | None known |
| T4 | Spend credits silently or skip confirmation | Host-only `SpendConfirmation` (D8); cost shown from details; balance-drop detection with suspension and alert (D16) | Cannot be fully prevented: a plugin can call the store's purchase endpoint with `fetch` or under-report a cost. Detection is after the fact and only as good as the balance the plugin reports; mitigated by warnings, revocation and consent wording |
| T5 | Freeze or crash the app, interrupt playback | Worker isolates, CPU/memory/stack/time/output limits, watchdog (D4), fault suspension | Native QuickJS bug reachable from JS |
| T6 | Escape the interpreter into native code | Minimal shim, no std/os/module loader, pinned quickjs-ng with security updates, fuzzing in CI, memory limits | Zero-day in QuickJS; patched by app update, plugin revocation |
| T7 | Scan or attack the local network (SSRF) | Private-address blocking after resolution, connect to vetted IP, redirect re-checks (D5) | None known |
| T8 | Write malware or overwrite files via downloads | Plugins return descriptors only; host chooses paths and file names, checks sizes and checksums | None in this change; download manager enforces the rest |
| T9 | Run custom code on downloaded bytes or extract keys | Only host ciphers (AES-CTR/GCM); keys in host secure storage; keys redacted from logs | Store-delivered keys are as trustworthy as the store; no circumvention is possible because the host only decrypts what the entitled store provides |
| T10 | Ship a malicious update, escalate permissions, or take over an installed id | Key pinning, rotation statements, same-id installs as updates, unsigned never replaces signed, signature fetch errors fail, downgrade refusal, permission-diff re-consent (D9) | Compromised publisher key until revoked; unsigned plugins rely on the user reading the warning |
| T11 | Tamper with the package in transit or on disk | Signature over canonical manifest, bundle hash checked at install and every load | None known |
| T12 | Forge or roll back the revocation list | Signed by the first-party key, shipped in the app, sequence numbers (D9) | Revocation reaches users only with an app update |
| T13 | Phish via UI text (fake prompts, spoofed costs) | Plugin strings rendered as plain text, truncated, attributed; all prompts are host widgets | None known |
| T14 | Leak secrets through logs or crash reports | Host-side redaction before storage/export; logs unreadable by plugins | Secrets the plugin obfuscates before logging (e.g. base64); logs never leave the device without user export |
| T15 | Exhaust storage | KV and secure-storage quotas, bounded logs, package size limit | None known |
| T16 | Archive attacks (zip slip, bombs, symlinks) | Strict archive reader with staging directory and byte budget | None known |

### D13. The `texts` capability reuses the descriptor pipeline with a stricter shape

`texts` adds two entry points, `searchTexts(query, page)` and `getTextDownload(id, format)`, validated in `packages/golpo_core/lib/src/plugins/contracts/` next to the audio contracts. A text item carries `formats` (`epub` | `mobi` | `txt`, each with optional size) and deliberately has no availability, price or credit field, so the acquisition and spend machinery can never be reached from a text. A `TextDownloadDescriptor` is a single file (HTTPS URL on the plugin allowlist, optional headers, size, sha256), a `format` that must equal the requested one, and optional `expiresAt`; it has no `contentKey` field, and a descriptor carrying one is rejected, which keeps DRM-protected ebooks out at the contract level. The 100 MB size ceiling is a constant in the shared policy file. File URLs go through the same `DomainAllowlist` matcher as audio descriptors (D5). `PluginGateway` gains `searchTexts` and `getTextDownload`, gated on the `texts` capability and covered by the same error mapping, back-off and sandbox limits as other entry points. The download itself, file validation and the library link live in `add-companion-texts`; this change only defines the contract and its validation. Alternative considered: reuse `search`/`getDownload` with a `kind` argument; rejected because a plugin could then be tricked into returning audio descriptors for texts (and vice versa) and capability gating would no longer separate the two.

### D14. Installing and updating from a link or a GitHub repository

- **Package fetch** (`packages/golpo_plugin_host/lib/src/install/package_fetch.dart`): a host-owned fetcher, separate from `host.fetch`, that follows up to 5 redirects by hand, re-running the HTTPS and private-address checks of D5 at every hop and enforcing the 5 MB budget on the streamed body. Needed because GitHub release asset URLs redirect to a different download host. Trust never comes from the URL: the hash and signature checks of D9 run on the downloaded bytes.
- **Repository resolver** (`.../install/repo_resolver.dart`): recognises `https://github.com/<owner>/<repo>` and calls the public, unauthenticated `GET https://api.github.com/repos/<owner>/<repo>/releases/latest` (which already excludes drafts and pre-releases), then filters assets by the `.golpo` suffix. No token is used or stored. Rate limiting (HTTP 403/429) and offline map to the "could not be checked right now" state. Alternative considered: cloning or reading the default branch for a package file — rejected, releases are the conventional place for built artefacts and give a version. Other forges are not resolved; their authors publish a direct package URL.
- **Update source** is stored in `plugin_installs` as `{ kind: bundled | repo | url | file, value }` with a per-plugin `updateChecks` flag. Repo sources compare the latest release's manifest version; URL sources use a conditional request (`If-None-Match` / `If-Modified-Since`) so only "latest"-style URLs ever update. Checks are throttled to once per 24 hours per plugin and run only on Wi-Fi unless started by hand.
- **Unsigned plugins** have no key to pin, so an update is treated as a fresh install of unverified code: full consent with an explicit warning, but the data of the installed plugin is kept only after that consent. Signed plugins pin the publisher key (D9) and refuse unsigned releases.
- **Store builds**: all of this is behind `GOLPO_STORE_SAFE` (D10) and is compiled out of store releases.
- **Privacy**: update checks disclose the device's IP address to GitHub or the package host; this is stated on the consent screen and can be turned off per plugin.

### D15. Manifest-link install normalises the unpacked form into the archive pipeline

An unpacked package (`manifest.json` + bundle, optional icon and `signature`) is turned into the same staging directory an archive produces, so everything after staging (manifest validation, canonical form, hash, signature, API negotiation, trust classification, consent, atomic commit) is the one code path of D9 and D14. New code is limited to a source adapter in `packages/golpo_plugin_host/lib/src/install/unpacked_source.dart` that (1) reads the manifest through the strict reader (`packages/golpo_core/lib/src/plugins/`), (2) checks that the bundle name is a single relative file name (no scheme, authority, `/`, `..`), (3) obtains the bundle by resolving it against the manifest's own URL through the package fetcher of D14 (redirects allowed under the existing rules, one shared 5 MB budget) or from a user-picked local file, (4) writes the files to staging and hands over to the installer. The mandatory `bundle.sha256` is checked on the received bytes before any parsing; a picked file that does not match fails exactly like a downloaded one. Repository releases extend the resolver of D14 with a fixed precedence: `.golpo` asset, then `manifest.json` plus the bundle it names among the release assets. The update source is stored as the manifest URL or repository address (`kind: url | repo`), with the same daily throttle, downgrade and key-pinning rules. The whole adapter sits behind `GOLPO_STORE_SAFE` (D10) and is tree-shaken from store builds. Unsigned means unverified with the warning that cannot be switched off in any flavour.

The adapter also requests `signature` (and the icon) beside the manifest; only not-found means unsigned (D9), so a flaky or hostile host cannot strip a signature to downgrade an update.

Alternatives considered: letting a manifest carry an absolute bundle URL (rejected: a signed or reviewed manifest could then point anywhere, and the host/path checks become a per-install allowlist); a separate installer for the unpacked form (rejected: two validation paths drift apart, the archive path is already fuzzed); having the host zip the files itself and re-read the archive (rejected: needless round trip, though staging output must be byte-identical to that case, which a test asserts).

Risks: mutable files on a host (the bundle is replaced after the manifest is reviewed) are caught by the hash, which is mandatory; a manifest served without a signature is only as trusted as its host, hence unverified; hosts that serve the bundle with a different content type or redirect through a CDN are handled by the redirect rules and by ignoring content type.

### D16. Credit balance monitoring

`CreditLedger` in `packages/golpo_plugin_host/lib/src/gateway/credit_ledger.dart` stores the last `creditBalance` per account plugin (Drift table `plugin_credit_ledger`). It records the balance from every `getAccount`, takes a fresh `getAccount` immediately before and after each `acquire`, and computes the expected drop from confirmed `SpendConfirmation` costs. An unexplained drop, or a drop larger than confirmed, suspends the plugin through the scheduler's suspended state (D2, sandbox lifecycle), writes an audit entry, and raises a host alert. Increases (refunds, monthly credits) are accepted silently. This is detection after the fact, not prevention (T4): a plugin can spend through `fetch` and misreport its balance. Alternative considered: proxying store purchase endpoints through the host — impossible without knowing every store's protocol. Rejected.

### D17. One limits file and language-neutral test vectors

All limits (sandbox CPU, heap, stack, deadlines, output, queue; fetch size, timeout, concurrency; storage and secure-storage quotas; package, manifest, icon and text-download ceilings; log bounds) are `const` values in `packages/golpo_plugin_host/lib/src/policy.dart`, next to `GOLPO_STORE_SAFE`; code elsewhere imports them. Manifest, allowlist, package and fetch-safety rules are also expressed as JSON vectors in `tools/plugin-fixtures/vectors/` (`input`, `expected` code) that the Dart tests in `golpo_core` and `golpo_plugin_host` load, so the SDK in add-reference-plugins can run the same vectors.

### D18. Deferred: registry and verified publishers

Owner decision: v1 has no registry. Deferred to a later change (working name `add-plugin-registry`): a signed registry index with sequence and rollback protection, a root key hierarchy with a registry key, verified publisher keys and the `verified` trust level, browsing and installing registry plugins (including in the store flavour), registry updates and registry-delivered revocation. v1 keeps the seams: trust classification is one function, update sources are a tagged kind, and revocation entries have the format a future index will reuse.

## Risks / Trade-offs

- [Revocation reaches users only through app updates in v1] → open-flavour update checks prompt for app updates; the registry change (D18) adds faster revocation.
- [A repository is taken over and ships a malicious release] → signed plugins are protected by key pinning; unsigned ones always re-show the unverified warning and full consent, and nothing installs without a tap.
- [GitHub API rate limits unauthenticated lookups] → once-a-day throttle per plugin, cached ETags, and a clear retry state.

- [In-process isolation: a QuickJS memory-safety bug can crash or compromise the app] → keep the shim tiny, disable unused features, pin and track quickjs-ng security releases, nightly fuzzing (task 2.15), memory/stack limits; an Android isolated-process service is a possible later hardening, iOS has no equivalent for third-party apps.
- [Per-plugin isolates cost memory (roughly a few MB each plus the 64 MB heap ceiling)] → cap of 6 loaded runtimes, idle unload after 5 minutes.
- [Limits too tight for legitimate plugins (e.g. parsing a large catalogue page)] → limits are constants in one policy file, measured against reference plugins in `add-reference-plugins`, and raised by minor host releases without API changes.
- [Interrupt handler granularity means CPU overshoot of a few milliseconds] → acceptable; the spec allows up to 3 seconds for a 2 second budget.
- [System auth session cannot return cookies] → in-app web view path exists, with stricter isolation and an explicit domain bar.
- [Store reviewers may still object to downloadable plugins] → store builds contain only the bundled first-party plugins and no install path at all.
- [First-party key is a single point of trust] → held offline by the owner, used only in a manual workflow; compromise is handled by an app release shipping a new key and a revocation list entry.

## Migration Plan

New functionality; no data migration. The Drift tables are created by a schema migration added in this change. Rollout: the Plugins screen ships behind the existing Settings tab; the first-party key and revocation list are assets in `packages/golpo_plugin_host/assets/trust/`. Rollback: disabling the plugin runtime in a hotfix leaves downloaded books playable because the library never depends on a plugin being loaded.

## Open Questions

- Final default limits (CPU, heap, timeouts) after measuring the reference plugins; constants only, no spec change in structure.
- Resolved by the owner (2026-12-09): no registry in v1 (D18); unverified plugins may declare `account` with a strong warning at install and at every sign-in (D7).
