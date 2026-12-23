# Spec Delta

## ADDED Requirements

### Requirement: Host API 1.1
The host SHALL support host API 1.1, which adds `host.settings.secret` and the optional `sha1` of a download file, and nothing else. A plugin that declares `1.0` SHALL keep running unchanged and SHALL NOT see `host.settings.secret`. A host that supports only 1.0 SHALL refuse a plugin that declares 1.1 with the existing "needs a newer Golpo" message.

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

### Requirement: SHA-1 of a download file
A download file MAY carry `sha1`, exactly 40 lower-case hex digits: the SHA-1 of the file as served. A malformed `sha1` SHALL reject the whole descriptor with `plugin-fault` reason `invalid-descriptor`. A file MAY carry both `sha256` and `sha1`, and then both are checked.

#### Scenario: Descriptor with SHA-1 accepted
- **WHEN** a plugin declaring API 1.1 returns a file with `sha1` `0123456789abcdef0123456789abcdef01234567`
- **THEN** the host accepts the descriptor and keeps the digest for verification

#### Scenario: Malformed SHA-1 rejected
- **WHEN** a file carries `sha1` with 39 digits or upper-case letters
- **THEN** the host rejects the descriptor with `plugin-fault` reason `invalid-descriptor`
