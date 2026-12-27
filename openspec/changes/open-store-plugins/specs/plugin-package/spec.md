# Spec Delta

## MODIFIED Requirements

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
- **THEN** the host treats the package as unsigned and it can only be installed as unverified, after the unverified warning and the risk tick

### Requirement: Unpacked package form
Besides the archive, a plugin MAY be offered in an unpacked form: a `manifest.json` plus the bundle file it names, served from the same directory, with an optional icon (`icon.png` or `icon.svg`, at most 256 KB) and an optional detached `signature` file beside the manifest. The host SHALL normalise it into the same staging layout as an archive and apply the same validation. Both editions accept the unpacked form.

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
