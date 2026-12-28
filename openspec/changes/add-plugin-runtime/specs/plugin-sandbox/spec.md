# Spec Delta

## Purpose

Runs plugin JavaScript in an embedded, isolated interpreter so that a buggy or hostile plugin can reach nothing but the host API granted to it, cannot exhaust the device, and can never crash, freeze or interrupt the app or audio playback.

## ADDED Requirements

### Requirement: One isolated context per plugin
Each loaded plugin SHALL run in its own JavaScript runtime and context with its own heap. No object, global, prototype or module state SHALL be shared between plugins, and a plugin SHALL have no reference to any other plugin, to the library database, or to app state.

#### Scenario: Globals do not leak between plugins
- **WHEN** plugin A sets `globalThis.shared = 42` and plugin B reads `globalThis.shared`
- **THEN** plugin B observes `undefined`

#### Scenario: Prototype pollution stays contained
- **WHEN** plugin A assigns `Object.prototype.polluted = true`
- **THEN** objects in plugin B and host-provided results for plugin B do not have a `polluted` property

#### Scenario: No handle to other plugins
- **WHEN** a hostile plugin enumerates every reachable global and host object
- **THEN** it finds no function or value that addresses another plugin or the library

### Requirement: No ambient authority
The sandbox SHALL expose only standard ECMAScript built-ins plus the host API object for the plugin's granted capabilities. It MUST NOT expose file system, process, OS, module loading, dynamic native code, timers that outlive a call, `XMLHttpRequest`, `WebSocket`, or any ambient network primitive.

#### Scenario: File system is unreachable
- **WHEN** a plugin calls `require('fs')`, `import('fs')` or `std.open('/etc/hosts')`
- **THEN** the call throws a reference or type error and no file is read

#### Scenario: Ambient network is unreachable
- **WHEN** a plugin references `XMLHttpRequest`, `WebSocket` or a global `fetch` other than the host-provided one
- **THEN** the identifier is undefined and no network connection is opened

#### Scenario: Dynamic code from the network is not loadable
- **WHEN** a plugin fetches JavaScript text from an allowlisted domain and attempts to load it as a module
- **THEN** module loading is unavailable and the attempt throws

### Requirement: Evaluation of strings is contained
`eval` and `Function` constructors MAY remain available as part of ECMAScript, but code they create SHALL run in the same plugin context with the same limits and grants, and SHALL gain no additional authority.

#### Scenario: Eval does not escalate
- **WHEN** a plugin evaluates a string that attempts to access host internals
- **THEN** the evaluated code sees the same globals as the plugin and the attempt fails

### Requirement: CPU time limit per call
Each entry-point invocation SHALL be bounded by a CPU budget (default 2 seconds of interpreter execution, excluding time awaiting host services). When the budget is exceeded the host MUST interrupt execution and fail the call with `plugin-fault` reason `cpu-limit`.

#### Scenario: Infinite loop is interrupted
- **WHEN** a plugin's `search` entry point runs `while (true) {}`
- **THEN** the call fails with `plugin-fault` reason `cpu-limit` within 3 seconds and the app UI remains responsive

#### Scenario: Waiting on fetch does not consume CPU budget
- **WHEN** a plugin awaits a host `fetch` that takes 5 seconds to respond and then returns quickly
- **THEN** the call succeeds because waiting time is not counted against the CPU budget

### Requirement: Wall-clock call duration limit
Each entry-point invocation SHALL be bounded by a wall-clock deadline (default 30 seconds; 120 seconds for `signIn`, `acquire` and `getDownload`), paused while a host-owned sheet waits for the user (such a sheet closes itself after 15 minutes). When the deadline passes, the host MUST cancel the call, abort its pending host operations, and fail it with `plugin-fault` reason `timeout`.

#### Scenario: Never-resolving promise times out
- **WHEN** a plugin's `getDetails` returns a promise that never settles
- **THEN** the call fails with `plugin-fault` reason `timeout` after 30 seconds

#### Scenario: Time waiting for the user is not counted
- **WHEN** a `signIn` call opens a sign-in sheet and the user takes 5 minutes to sign in, including a two-factor code
- **THEN** the call is not timed out, because the deadline is paused while the host sheet waits for the user

#### Scenario: Pending fetch is aborted on timeout
- **WHEN** a call times out while a host `fetch` it started is in flight
- **THEN** the host aborts that request and discards its response

### Requirement: Memory limit
Each plugin runtime SHALL have a heap limit (default 64 MB) and a stack size limit. Exceeding either MUST abort the current call with `plugin-fault` reason `memory-limit` and dispose of the runtime; the next call starts a fresh runtime.

#### Scenario: Unbounded allocation is stopped
- **WHEN** a plugin pushes strings into an array without bound
- **THEN** the call fails with `plugin-fault` reason `memory-limit` and the app process is not terminated by the operating system

#### Scenario: Deep recursion is stopped
- **WHEN** a plugin recurses without a base case
- **THEN** the call fails with `plugin-fault` reason `memory-limit` and no native stack overflow occurs

### Requirement: Output size limit
Each value a plugin returns to the host or passes to a host service SHALL be bounded (default 2 MB serialised, nesting depth 32, 5,000 array items). Values exceeding a bound MUST be rejected with `plugin-fault` reason `output-limit` and never partially consumed.

#### Scenario: Oversized search result rejected
- **WHEN** a plugin returns a search page of 3 MB serialised
- **THEN** the call fails with `plugin-fault` reason `output-limit` and no results are shown from it

#### Scenario: Deeply nested object rejected
- **WHEN** a plugin returns an object nested 1,000 levels deep
- **THEN** the call fails with `plugin-fault` reason `output-limit` without exhausting host memory

### Requirement: Returned values are data only
Values crossing from a plugin to the host SHALL be plain JSON data. Functions, symbols, getters, proxies, cyclic structures and non-JSON numbers MUST be rejected or stripped during conversion, and the host MUST never call back into plugin-supplied objects while converting them.

#### Scenario: Getter trap is not executed by the host
- **WHEN** a plugin returns an object with a getter that loops forever
- **THEN** the host does not invoke the getter and the call fails with `plugin-fault` reason `invalid-output`

#### Scenario: Cyclic result rejected
- **WHEN** a plugin returns an object that references itself
- **THEN** the call fails with `plugin-fault` reason `invalid-output`

### Requirement: Off-UI-thread execution
Plugin code SHALL never execute on the UI thread or the audio playback thread. A plugin call that is slow, blocked or crashing MUST NOT interrupt playback, and MUST NOT raise the share of dropped frames by more than 5 percentage points over the share measured on the same device, in the same optimised (profile) build, with no plugin misbehaving.

#### Scenario: Playback continues during a runaway plugin
- **WHEN** audio is playing and a plugin enters an infinite loop during a search
- **THEN** playback continues without gaps and the Now Playing controls still respond

#### Scenario: UI stays responsive
- **WHEN** a plugin call consumes its full CPU budget
- **THEN** the app keeps rendering and accepts taps throughout

### Requirement: Crash containment
A fault in a plugin runtime (uncaught exception, interpreter error, runtime disposal) SHALL be contained to that plugin's current call. Other plugins and the app SHALL continue unaffected, and a plugin that faults 5 times within 10 minutes SHALL be suspended until the user re-enables it or the app restarts.

#### Scenario: Uncaught exception becomes a plugin fault
- **WHEN** a plugin's entry point throws `new Error('boom')`
- **THEN** the call fails with `plugin-fault` reason `exception` and other plugins' calls still succeed

#### Scenario: Repeatedly faulting plugin is suspended
- **WHEN** a plugin faults on 5 calls within 10 minutes
- **THEN** the host suspends it, stops routing calls to it, and the plugin list shows it as "Paused after repeated errors"

### Requirement: Deterministic lifecycle
A plugin runtime SHALL move only through the states `unloaded`, `loading`, `ready`, `busy`, `suspended` and `disposed`. Loading SHALL verify the bundle hash, evaluate the bundle once, and confirm the entry points required by its capabilities exist. Idle runtimes SHALL be unloaded after 5 minutes and reloaded on demand.

#### Scenario: Missing entry point fails load
- **WHEN** a plugin declares capability `search` but its bundle does not export `search`
- **THEN** loading fails with `plugin-fault` reason `missing-entry-point` naming `search`

#### Scenario: Idle runtime is unloaded
- **WHEN** a loaded plugin receives no call for 5 minutes
- **THEN** its runtime is disposed and its memory released, and the next call reloads it

#### Scenario: Top-level code limited at load
- **WHEN** a bundle's top-level code runs an infinite loop
- **THEN** loading fails with `plugin-fault` reason `cpu-limit` and the plugin is marked as failed to load

### Requirement: Concurrency per plugin
The host SHALL serialise calls into a single plugin runtime with at most 4 queued calls per plugin; further calls MUST fail fast with `rate-limited`. Different plugins SHALL run concurrently and independently. When every loaded runtime is busy, a waiting plugin's call SHALL start within 5 seconds: the host stops the call that has run longest, never one that spends a credit, signs in or out, or has opened the sign-in sheet. The stopped call MUST fail with `rate-limited` and MUST NOT count as a fault.

#### Scenario: Queue overflow fails fast
- **WHEN** 6 calls are made to one plugin while its first call is still running
- **THEN** 4 are queued and the 6th fails immediately with `rate-limited`

#### Scenario: Slow plugin does not delay another plugin
- **WHEN** plugin A is mid-way through a 20 second call and plugin B receives a search call
- **THEN** plugin B's call starts without waiting for plugin A

#### Scenario: Six hanging plugins do not lock out a seventh
- **WHEN** six plugins hang in a search call and another plugin receives a search call
- **THEN** that call starts within 5 seconds, at most 6 runtimes are loaded, and one of the hanging calls fails with `rate-limited` without counting as a fault

### Requirement: Cancellation
The host SHALL be able to cancel any in-flight call. Cancellation MUST stop further interpreter execution for that call, abort its pending host operations, and resolve the call as cancelled without delivering a result.

#### Scenario: User leaves the search screen
- **WHEN** a search call is in flight and the caller cancels it
- **THEN** the call ends as cancelled, its pending fetches are aborted, and any late result is discarded

### Requirement: Per-plugin structured logs
The host SHALL keep a structured log per plugin (timestamp, level, message, call id, entry point), bounded to the most recent 1,000 entries or 512 KB, viewable from the plugin detail screen and exportable by the user. Plugins SHALL NOT read their own or others' logs.

#### Scenario: Plugin log entry recorded
- **WHEN** a plugin calls `host.log.info('page 2 loaded')` during a search
- **THEN** the plugin's log shows that message with level info, the call id and entry point `search`

#### Scenario: Log is bounded
- **WHEN** a plugin writes 5,000 log entries
- **THEN** only the most recent 1,000 are retained and the app's storage use for logs does not grow further

#### Scenario: Log viewer is accessible
- **WHEN** a screen reader user opens the plugin log
- **THEN** each entry is announced with its level, time and message and the text respects the system text scale

### Requirement: Secret redaction in logs
The host SHALL redact secrets before any log entry is stored or exported: values held in the plugin's secure storage, `Authorization`, `Cookie` and `Set-Cookie` header values, URL query parameters named like tokens, keys or passwords, and content keys. Redacted values MUST be replaced by `[redacted]`.

#### Scenario: Plugin logs its own token
- **WHEN** a plugin reads its access token from secure storage and logs it
- **THEN** the stored entry shows `[redacted]` in place of the token

#### Scenario: Host fetch logging omits authorization
- **WHEN** the host records a fetch made with an `Authorization` header
- **THEN** the log entry shows the URL and status with the header value as `[redacted]`
