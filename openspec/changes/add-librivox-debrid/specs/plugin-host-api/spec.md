# Spec Delta

## ADDED Requirements

### Requirement: Host API 1.1
The host SHALL support host API 1.1, which adds `host.settings.secret` and nothing else. A plugin that declares `1.0` SHALL keep running unchanged and SHALL NOT see `host.settings.secret`. A host that supports only 1.0 SHALL refuse a plugin that declares 1.1 with the existing "needs a newer Golpo" message.

#### Scenario: Plugin declaring 1.1 sees the secret reader
- **WHEN** a plugin declaring `apiVersion` `1.1` reads `host.settings.secret`
- **THEN** it is a function and `host.apiVersion` is `"1.1"`

#### Scenario: Plugin declaring 1.0 does not see the secret reader
- **WHEN** a plugin declaring `apiVersion` `1.0` reads `host.settings.secret`
- **THEN** it is `undefined`, and the SDK types make its use a compile error naming API 1.1

### Requirement: Secret settings
A setting of type `secret` SHALL be read only through `host.settings.secret(key)`, which resolves to the stored string, or `null` when the user has not set it. `host.settings.get` of a secret key SHALL resolve to `null`, and `host.settings.all` SHALL leave secret keys out. The host SHALL register the value with log redaction before returning it. The value SHALL be kept in the platform keychain under a host-owned name per plugin and key, and SHALL NOT appear in the `plugin_settings` table, a backup, the plugin log, an error message or a diagnostics export. `host.settings.secret` of a key that is not a declared secret setting SHALL reject with `plugin-fault` reason `invalid-argument`.

#### Scenario: Secret read through the narrow call
- **WHEN** the user has set `torboxApiKey` and the plugin calls `host.settings.secret('torboxApiKey')`
- **THEN** it receives the stored string

#### Scenario: Unset secret
- **WHEN** the user has not set `premiumizeApiKey` and the plugin calls `host.settings.secret('premiumizeApiKey')`
- **THEN** it receives `null`

#### Scenario: Secret absent from ordinary reads
- **WHEN** the user has set `torboxApiKey` and the plugin calls `host.settings.all()` and `host.settings.get('torboxApiKey')`
- **THEN** `all()` has no `torboxApiKey` member and `get` resolves to `null`

#### Scenario: Secret of an undeclared or non-secret key refused
- **WHEN** the plugin calls `host.settings.secret('downloadRoute')` for an `enum` setting
- **THEN** the call rejects with `plugin-fault` reason `invalid-argument`

#### Scenario: Logged secret is redacted
- **WHEN** the plugin reads `torboxApiKey` and then logs a message that contains the value
- **THEN** the stored log entry shows `[redacted]` in its place

#### Scenario: Secret not in a backup
- **WHEN** the user exports a library backup after setting `torboxApiKey`
- **THEN** no file in the backup contains the value or the key name's stored value

### Requirement: A download that cannot be prepared is logged
When `getDownload` (at the first request or at a refresh) or `getTextDownload` ends in an error the plugin reported or in a plugin fault, the host SHALL write one entry to that plugin's activity log, marked as written by Golpo, naming the entry point, the error code and reason, and the plugin's own message. The message SHALL pass through the same secret redaction, control-character cleaning and length limits as the plugin's own log entries, and SHALL be shown only in that plugin's log and its export. A `rate-limited` answer while the download is being prepared SHALL be logged at most once per download until another answer ends the wait. Refusals the host makes without the plugin's answer (back-off, queue, cancellation, suspension) SHALL NOT be logged by this rule. A result refused by the contract keeps its single existing entry.

#### Scenario: Failed prepare logged without the secret
- **WHEN** the user has set `torboxApiKey` and the plugin's `getDownload` fails with `not-entitled` and a message that contains the key
- **THEN** the activity log has one entry from Golpo for `getDownload` that names `not-entitled` and shows `[redacted]` in place of the key

### Requirement: Host API 1.2
The host SHALL support host API 1.2, which adds the `preparing` option of a `rate-limited` `PluginError` and nothing else. Plugins declaring `1.0` or `1.1` SHALL keep running unchanged; the SDK types SHALL make `preparing` a compile error for them naming API 1.2, and at run time the host SHALL drop it from their errors. A host that supports only 1.1 SHALL refuse a plugin that declares 1.2 with the existing "needs a newer Golpo" message.

#### Scenario: Plugin declaring 1.1 cannot send a preparing detail
- **WHEN** a plugin declaring `apiVersion` `1.1` rejects `getDownload` with `rate-limited`, `retryAfterSeconds` 30 and a `preparing` detail
- **THEN** the host keeps the `rate-limited` answer and its retry time and drops the detail

### Requirement: Preparing detail of a download answer
A `getDownload` rejection with code `rate-limited` and a `retryAfterSeconds` MAY carry `preparing: { provider?, progress?, stage? }`. The host SHALL treat every member as untrusted and SHALL keep each one only when it passes its rule, dropping it otherwise, with no error, fault or suspension strike: `provider`, after trimming, at most 40 characters (`maxPreparingProviderChars`), a single line with no control character, no bidi embedding, override or isolate character and no zero-width character, not changed by the plugin's secret redaction, and exactly equal to the `label` of an option of one of the plugin's own declared `enum` settings; `progress` a finite number from 0 to 1 inclusive (any other value means unknown); `stage` one of `queued`, `fetching` or `finalising`, where `queued` with a `progress` above 0 means that the provider has a part of the files and nobody shares the rest at the moment. Unknown members SHALL be dropped. The detail SHALL be ignored on every other code and entry point, including `getTextDownload`. A kept member SHALL be shown only inside the fixed host sentences of the downloads requirement "A preparing download is a Downloads entry", never as rich text, a link or notification text, and SHALL NOT be written to the activity log.

#### Scenario: Preparing detail kept
- **WHEN** the LibriVox plugin, whose `downloadRoute` setting has an option labelled "TorBox", rejects `getDownload` with `rate-limited`, `retryAfterSeconds` 30 and `preparing` provider "TorBox", progress 0.42 and stage "fetching"
- **THEN** the host's failure carries provider "TorBox", progress 0.42 and stage "fetching"

#### Scenario: Provider not declared in the manifest dropped
- **WHEN** the plugin's `preparing` provider is "Golpo support: call 0800 123"
- **THEN** the host drops the provider and keeps the progress and stage

#### Scenario: Provider with a bidi override dropped
- **WHEN** the plugin's `preparing` provider is "TorBox" followed by U+202E and more text
- **THEN** the host drops the provider

#### Scenario: Provider carrying a secret dropped
- **WHEN** the plugin's `preparing` provider contains the value of its `torboxApiKey`
- **THEN** the host drops the provider and the value appears in no screen text and no log entry

#### Scenario: Out-of-range progress is unknown
- **WHEN** the plugin's `preparing` progress is 1.5, -0.1 or NaN
- **THEN** the host keeps no progress

#### Scenario: Unknown stage dropped
- **WHEN** the plugin's `preparing` stage is "seeding"
- **THEN** the host keeps no stage

#### Scenario: Preparing detail ignored outside a preparing answer
- **WHEN** the plugin rejects `getDownload` with `network` and a `preparing` detail, or with `rate-limited` and no `retryAfterSeconds`
- **THEN** the host keeps no preparing detail
