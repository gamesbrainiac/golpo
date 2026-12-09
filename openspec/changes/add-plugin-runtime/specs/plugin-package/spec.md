# Spec Delta

## Purpose

Defines the plugin package that Golpo accepts: a signed archive holding a manifest and a single JavaScript bundle, how its integrity, authorship and API compatibility are established, and the errors reported when a package is rejected.

## ADDED Requirements

### Requirement: Package layout
A plugin package SHALL be a single archive containing exactly a `manifest.json`, one JavaScript bundle file named by the manifest, an optional icon (PNG or SVG, at most 256 KB) and an optional detached `signature` file. The host MUST reject any archive containing other entries, nested archives, absolute paths, `..` path segments, symbolic links, or an uncompressed size above 5 MB.

#### Scenario: Well-formed package is accepted for validation
- **WHEN** the host reads an archive containing only `manifest.json`, the bundle named in it, an icon and `signature`
- **THEN** the package proceeds to manifest validation

#### Scenario: Extra executable entry is rejected
- **WHEN** the archive also contains a `lib/native.so` entry
- **THEN** the host rejects the package with error `package.unexpected-entry` naming `lib/native.so`

#### Scenario: Path traversal entry is rejected
- **WHEN** an archive entry is named `../../manifest.json`
- **THEN** the host rejects the package with error `package.unsafe-path` and writes nothing outside its staging area

#### Scenario: Decompression bomb is rejected
- **WHEN** the archive's entries would expand beyond 5 MB
- **THEN** the host stops extracting at the limit and rejects the package with error `package.too-large`

### Requirement: Manifest identity fields
The manifest SHALL declare `id` (reverse-DNS, lowercase, 3 to 100 characters), `name` (1 to 40 characters), `version` (semantic version), `author` (name and optional URL), `description` (at most 300 characters) and `apiVersion` (major.minor). The `id` SHALL be immutable across updates of the same plugin.

#### Scenario: Valid identity
- **WHEN** a manifest declares `id` `org.librivox.catalog`, `version` `1.2.0` and `apiVersion` `1.0` with all other identity fields present
- **THEN** identity validation passes

#### Scenario: Malformed id
- **WHEN** a manifest declares `id` `LibriVox Catalog`
- **THEN** validation fails with error `manifest.invalid-field` for field `id`

#### Scenario: Missing version
- **WHEN** a manifest omits `version`
- **THEN** validation fails with error `manifest.missing-field` for field `version`

### Requirement: Declared capabilities
The manifest SHALL declare a non-empty `capabilities` list whose members are drawn only from `search`, `source`, `account`, `metadata`, `progress-sync` and `texts`. A plugin SHALL only be offered host calls for the capabilities it declares.

#### Scenario: Known capabilities accepted
- **WHEN** a manifest declares capabilities `search`, `source` and `account`
- **THEN** validation passes and the plugin is recorded with those three capabilities

#### Scenario: Unknown capability rejected
- **WHEN** a manifest declares capability `filesystem`
- **THEN** validation fails with error `manifest.unknown-capability` naming `filesystem`

#### Scenario: Empty capability list rejected
- **WHEN** a manifest declares an empty `capabilities` list
- **THEN** validation fails with error `manifest.missing-field` for field `capabilities`

#### Scenario: Texts capability accepted
- **WHEN** a manifest declares capabilities `texts` and `search`
- **THEN** validation passes and the plugin is recorded as able to search for and provide ebook files as well as audiobooks

#### Scenario: Texts alone is allowed
- **WHEN** a manifest declares only `texts` with a network allowlist for its catalogue and file hosts
- **THEN** validation passes and the plugin is never asked for audiobook search results or downloads

#### Scenario: Source without search is allowed
- **WHEN** a manifest declares only `metadata`
- **THEN** validation passes and the plugin is never asked for search results

### Requirement: Declared network permissions
The manifest SHALL declare `permissions.network` as a list of exact host names or single-level wildcard host names (`*.example.com`). IP literals, `localhost`, bare top-level or public-suffix wildcards (`*`, `*.com`, `*.co.uk`) and entries with schemes, ports or paths MUST be rejected. An empty list means no network access.

#### Scenario: Exact and wildcard domains accepted
- **WHEN** a manifest declares network permissions `librivox.org` and `*.archive.org`
- **THEN** validation passes and both entries are recorded in the plugin's allowlist

#### Scenario: Over-broad wildcard rejected
- **WHEN** a manifest declares network permission `*.com`
- **THEN** validation fails with error `manifest.invalid-permission` naming `*.com`

#### Scenario: IP literal rejected
- **WHEN** a manifest declares network permission `192.168.1.10`
- **THEN** validation fails with error `manifest.invalid-permission` naming `192.168.1.10`

### Requirement: Declared sign-in domains
A manifest declaring the `account` capability MUST declare `permissions.signIn`, a non-empty list of exact host names, each also matched by its network permissions; other manifests MUST NOT declare it. Only these hosts may be opened by the sign-in sheet or have cookies captured, and the consent screen lists them.

#### Scenario: Account plugin with sign-in domains
- **WHEN** a manifest declares `account`, network `*.mockstore.test` and sign-in `login.mockstore.test`
- **THEN** validation passes and `login.mockstore.test` is recorded as its sign-in domain

#### Scenario: Account plugin without sign-in domains
- **WHEN** a manifest declares `account` and no `permissions.signIn`
- **THEN** validation fails with error `manifest.inconsistent-permissions` for field `permissions.signIn`

#### Scenario: Sign-in domain outside the network permissions
- **WHEN** a manifest declares sign-in `accounts.example.com` but no network permission matching it
- **THEN** validation fails with error `manifest.invalid-permission` naming `accounts.example.com`

#### Scenario: Sign-in domains without account
- **WHEN** a manifest declaring only `search` declares `permissions.signIn`
- **THEN** validation fails with error `manifest.inconsistent-permissions`

### Requirement: Declared storage permissions
The manifest SHALL declare `permissions.secureStorage` as a boolean. A plugin that declares the `account` capability MUST declare `secureStorage: true`; a plugin that does not declare it SHALL have no secure-storage access at runtime.

#### Scenario: Account plugin without secure storage is rejected
- **WHEN** a manifest declares capability `account` and `secureStorage: false`
- **THEN** validation fails with error `manifest.inconsistent-permissions`

#### Scenario: Plugin without secure storage
- **WHEN** a manifest declares `secureStorage: false` and only the `search` capability
- **THEN** validation passes and the permission summary lists no secure storage access

### Requirement: Settings schema
The manifest MAY declare a `settings` list. Each entry SHALL have a `key`, a `label` (at most 40 characters), a `type` from `string`, `boolean`, `enum` and `integer`, a default value valid for its type, and for `enum` a list of options with labels. Secret-typed settings are not allowed; credentials MUST go through the sign-in flow.

#### Scenario: Valid settings schema
- **WHEN** a manifest declares a setting `region` of type `enum` with options `us`, `uk`, `de` and default `us`
- **THEN** validation passes and the setting is available to the settings screen

#### Scenario: Default does not match type
- **WHEN** a manifest declares a setting of type `integer` with default `"ten"`
- **THEN** validation fails with error `manifest.invalid-setting` naming the setting key

#### Scenario: Password setting rejected
- **WHEN** a manifest declares a setting of type `password`
- **THEN** validation fails with error `manifest.invalid-setting` explaining that credentials must use sign-in

### Requirement: Bundle integrity hash
The manifest SHALL declare `bundle.sha256`, the lowercase hex SHA-256 of the bundle file. The host MUST compute the hash of the bundle bytes it will execute and reject the package on mismatch, and MUST re-check the stored bundle's hash every time it loads the plugin.

#### Scenario: Matching hash
- **WHEN** the computed SHA-256 of the bundle equals `bundle.sha256`
- **THEN** integrity validation passes

#### Scenario: Tampered bundle at install
- **WHEN** one byte of the bundle differs from the bytes that produced `bundle.sha256`
- **THEN** the host rejects the package with error `package.hash-mismatch`

#### Scenario: Bundle tampered on device after install
- **WHEN** the stored bundle file of an installed plugin is modified and the plugin is next loaded
- **THEN** the host refuses to load it, marks the plugin as `damaged`, and offers reinstall

### Requirement: Publisher signature
The package SHALL carry an ed25519 signature by the publisher key over the canonical bytes of the manifest (which binds the bundle hash). The manifest SHALL name the signing key by its key id. The host MUST verify the signature before any plugin code is parsed or executed.

#### Scenario: Valid signature from known key
- **WHEN** the signature verifies against the publisher key named in the manifest
- **THEN** the package is attributed to that publisher

#### Scenario: Signature does not verify
- **WHEN** the manifest was altered after signing
- **THEN** the host rejects the package with error `package.bad-signature` and does not parse the bundle

#### Scenario: Missing signature
- **WHEN** the archive has no signature file
- **THEN** the host treats the package as unsigned and it can only be installed as unverified, outside App Store-safe mode

### Requirement: Canonical manifest form
The bytes covered by the signature SHALL be the manifest serialised in a canonical JSON form (UTF-8, sorted keys, no insignificant whitespace, no duplicate keys). The host MUST reject manifests with duplicate keys or that are not valid UTF-8.

#### Scenario: Reordered keys still verify
- **WHEN** a manifest's keys are reordered without changing values
- **THEN** the signature still verifies because it covers the canonical form

#### Scenario: Duplicate key rejected
- **WHEN** a manifest contains `"id"` twice with different values
- **THEN** the host rejects the package with error `manifest.duplicate-key`

### Requirement: API version negotiation
The host SHALL support a set of plugin API versions, identified as major.minor. A plugin whose `apiVersion` has a supported major and a minor no greater than the host's SHALL be compatible. A plugin with an unsupported major, or a newer minor, SHALL be reported as incompatible with the required host version.

#### Scenario: Older minor is compatible
- **WHEN** the host supports API `1.3` and a plugin declares `apiVersion` `1.1`
- **THEN** the plugin is compatible and receives API `1.1` behaviour

#### Scenario: Newer minor is incompatible
- **WHEN** the host supports API `1.3` and a plugin declares `apiVersion` `1.4`
- **THEN** compatibility check fails with error `package.api-too-new` stating that an app update is required

#### Scenario: Retired major is incompatible
- **WHEN** the host supports only API major `2` and a plugin declares `apiVersion` `1.2`
- **THEN** compatibility check fails with error `package.api-unsupported` stating that a plugin update is required

### Requirement: Validation error reporting
Every package rejection SHALL produce a structured error with a stable code, the offending field or entry where applicable, and a human-readable message. Validation SHALL report all manifest field errors found in one pass rather than only the first.

#### Scenario: Multiple field errors reported together
- **WHEN** a manifest has an invalid `id` and a missing `version`
- **THEN** the validation result lists both errors with their codes and fields

#### Scenario: Error message is user-presentable
- **WHEN** a package is rejected with `package.bad-signature`
- **THEN** the message explains in plain language that the plugin could not be verified and should not be trusted

### Requirement: Validation is offline
Package validation (layout, manifest, hash, signature against keys already on device, API compatibility) SHALL complete without network access.

#### Scenario: Validate a file while offline
- **WHEN** the device is offline and the user opens a plugin package file signed by a key already on device
- **THEN** validation completes and reports the package as valid with its publisher

### Requirement: Unpacked package form
Besides the archive, a plugin MAY be offered in an unpacked form: a `manifest.json` plus the bundle file it names, served from the same directory, with an optional icon (`icon.png` or `icon.svg`, at most 256 KB) and an optional detached `signature` file beside the manifest. The host SHALL normalise it into the same staging layout as an archive and apply the same validation. The unpacked form is accepted only outside App Store-safe mode.

#### Scenario: Well-formed unpacked package is accepted for validation
- **WHEN** the host obtains `manifest.json`, the bundle named in it, an icon and `signature` from one directory
- **THEN** the files are staged as an archive would be and the package proceeds to manifest validation

#### Scenario: Unpacked package without a signature
- **WHEN** only `manifest.json` and the bundle are present and the request for `signature` answers not found
- **THEN** the package is treated as unsigned and can only be installed as unverified

### Requirement: Signature fetch errors fail the install
When the host requests the `signature` of an unpacked package, only a not-found answer (HTTP 404 or 410, or an absent release asset) SHALL mean unsigned. Any other failure (timeout, offline, 5xx, redirect refusal, oversize) MUST fail the install with `package.signature-unavailable` and MUST NOT downgrade the package to unsigned.

#### Scenario: Signature request times out
- **WHEN** the manifest and bundle download but the `signature` request times out
- **THEN** the install fails with `package.signature-unavailable` and nothing is staged

#### Scenario: Signature server error
- **WHEN** the `signature` request answers HTTP 503
- **THEN** the install fails with `package.signature-unavailable` and the package is not shown as unverified

#### Scenario: Unpacked form in App Store-safe mode
- **WHEN** App Store-safe mode is on and an unpacked package is offered
- **THEN** the host refuses it with "Installing plugins from links isn't available in this version" and stages nothing

### Requirement: Unpacked bundle reference
In the unpacked form the manifest's bundle file name SHALL be a relative path of a single file name in the manifest's own directory. The host MUST reject absolute URLs, scheme-relative references, a different host, `..` or `/` segments and empty names, and MUST resolve the bundle only against the manifest's location.

#### Scenario: Bundle beside the manifest
- **WHEN** the manifest at `https://example.org/p/manifest.json` names `plugin.js`
- **THEN** the host fetches `https://example.org/p/plugin.js`

#### Scenario: Bundle named by an absolute URL
- **WHEN** the manifest names `https://evil.example/plugin.js`
- **THEN** the host rejects the package with error `package.bundle-other-host` and fetches nothing from that host

#### Scenario: Parent traversal in the bundle name
- **WHEN** the manifest names `../other/plugin.js`
- **THEN** the host rejects the package with error `package.bundle-path-invalid`

#### Scenario: Bundle file missing
- **WHEN** the bundle named in the manifest cannot be found beside it
- **THEN** the host rejects the package with error `package.bundle-missing` naming the file

### Requirement: Unpacked form is verified like an archive
The unpacked form SHALL be subject to the same manifest validation, canonical manifest form, signature verification and API version negotiation as an archive. The manifest MUST declare `bundle.sha256`, and the host MUST compute the hash of the bundle bytes it received and reject the package on mismatch, before parsing or executing any plugin code.

#### Scenario: Missing hash is rejected
- **WHEN** an unpacked manifest has no `bundle.sha256`
- **THEN** the host rejects the package with error `package.hash-missing`

#### Scenario: Hash mismatch
- **WHEN** the downloaded bundle differs from the hash in the manifest
- **THEN** the host rejects the package with error `package.hash-mismatch` and does not parse the bundle

#### Scenario: Signed unpacked package
- **WHEN** a `signature` beside the manifest verifies against the publisher key named in it
- **THEN** the package is attributed to that publisher exactly as for an archive

#### Scenario: Newer API minor
- **WHEN** an unpacked manifest declares an `apiVersion` newer than the host supports
- **THEN** the host fails with error `package.api-too-new`

### Requirement: Unpacked form size limits
The combined size of the manifest, bundle, icon and signature of an unpacked package SHALL NOT exceed the 5 MB limit of the archive form, the manifest SHALL NOT exceed 256 KB, and the host MUST stop reading a response at the limit.

#### Scenario: Oversized bundle
- **WHEN** the bundle response grows past the 5 MB budget
- **THEN** the host aborts with error `package.too-large` and stages nothing

#### Scenario: Oversized manifest
- **WHEN** the manifest response exceeds 256 KB
- **THEN** the host rejects the package with error `package.too-large`
