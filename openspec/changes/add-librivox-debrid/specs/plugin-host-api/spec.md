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
