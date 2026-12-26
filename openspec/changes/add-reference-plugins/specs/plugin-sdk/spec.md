# Spec Delta

## Purpose

Defines the author kit in `packages/plugin_sdk/`: typed host API definitions, a project template, a local test harness that behaves like the app's sandbox, a conformance suite, a CLI to bundle, validate, pack, sign and verify plugins, and documentation, so third parties can build conforming plugins without the app.

## ADDED Requirements

### Requirement: Typed host API and entry points
The SDK SHALL publish TypeScript types for host API 1.0 (`host.apiVersion`, `fetch` with User-Agent pass-through, `storage`, `secureStorage`, `auth` with `callbackUrl`, `settings`, `log`, `PluginError`), the manifest including `permissions.signIn`, and every entry point's arguments and results, including details `sampleUrl` and `sizeBytes`, `acquire(id, method, { confirmationToken })`, descriptors and `contentKey`, gated by declared capabilities and API minor.

#### Scenario: Valid plugin compiles
- **WHEN** an author implements `search` and `getDetails` against the SDK types
- **THEN** the project type-checks without errors

#### Scenario: Wrong result shape is a compile error
- **WHEN** a `search` implementation returns an item without `title`
- **THEN** type-checking fails and names the missing property

#### Scenario: Sign-in needs the account capability
- **WHEN** a plugin that does not declare `account` uses `host.auth.openSignIn`
- **THEN** type-checking fails naming `auth` and the `account` capability

#### Scenario: Acquire receives the confirmation token
- **WHEN** an author implements `acquire` against the SDK types
- **THEN** the third parameter is typed as `{ confirmationToken: string }`

#### Scenario: Member outside the declared API minor
- **WHEN** a plugin declaring `apiVersion` `1.0` uses a member added in a later minor
- **THEN** type-checking fails naming the member and the minor that introduced it

### Requirement: Project template
The CLI SHALL create a new plugin project from a template containing a manifest, a typed entry file, a sample fixture, a passing test and the build, pack and sign scripts. The generated project MUST build and pass its tests without edits and without network access after dependencies are installed.

#### Scenario: Scaffold a search plugin
- **WHEN** an author runs `golpo-plugin init org.example.books --capabilities search`
- **THEN** a project is created whose build and test commands succeed

#### Scenario: Refuse to overwrite
- **WHEN** the target directory exists and is not empty
- **THEN** the command exits with an error naming the directory and writes nothing

#### Scenario: Invalid id
- **WHEN** the author passes the id `My Plugin`
- **THEN** the command exits with the same `manifest.invalid-field` error the app reports for `id`

### Requirement: Single-file bundling
`golpo-plugin build` SHALL produce exactly one JavaScript bundle with no external imports, no dynamic `import()`, no Node.js built-ins and no `eval` or `Function` constructor use, and SHALL update `bundle.sha256` in the manifest. The bundle MUST be reproducible for identical inputs.

#### Scenario: Reproducible build
- **WHEN** the same source is built twice
- **THEN** both bundles are byte-identical and carry the same hash

#### Scenario: Node built-in rejected
- **WHEN** the source imports `node:fs`
- **THEN** the build fails naming the import and the file

#### Scenario: Bundle over the size limit
- **WHEN** the bundle exceeds the package size limit of 5 MB uncompressed
- **THEN** the build fails and reports the bundle size and the limit

### Requirement: Manifest validation matches the app
`golpo-plugin validate` SHALL apply the same manifest rules, error codes and one-pass error reporting as the app's package validation, verified against a shared set of valid and invalid manifest vectors that both implementations run in `make check`.

#### Scenario: Same errors as the app
- **WHEN** a manifest with an invalid `id` and a missing `version` is validated
- **THEN** the output lists `manifest.invalid-field` and `manifest.missing-field` together, exactly the codes the app reports for the same manifest (shared vector `multiple-errors-in-one-pass`)

#### Scenario: Shared vectors stay in sync
- **WHEN** a vector is added to the shared set and one implementation disagrees
- **THEN** the gate fails for that implementation

### Requirement: Pack, sign and verify
`golpo-plugin pack` SHALL produce a package that satisfies the app's package layout, and `golpo-plugin sign` SHALL add an ed25519 signature over the canonical manifest. `golpo-plugin verify` SHALL check layout, hash and signature and report the app's error codes. A package produced by the CLI SHALL pass the app's validation.

#### Scenario: Round trip
- **WHEN** an author builds, packs, signs and verifies a plugin
- **THEN** verification succeeds and prints the key id and bundle hash

#### Scenario: Tampered package fails verification
- **WHEN** one byte of the bundle is changed after signing
- **THEN** `verify` fails with `package.hash-mismatch`

#### Scenario: Unsigned package
- **WHEN** `verify` runs on a package without a signature
- **THEN** it reports the package as unsigned and exits non-zero unless `--allow-unsigned` is given

### Requirement: Unpacked output
`golpo-plugin pack --unpacked` SHALL write `manifest.json`, the bundle file, the optional icon and, when signing is requested, a `signature` file into one output directory, with `bundle.sha256` filled in from the built bundle and the bundle named by a relative file name. `golpo-plugin verify` SHALL accept such a directory and report the app's error codes.

#### Scenario: Emit unpacked form with hash
- **WHEN** an author runs `golpo-plugin pack --unpacked`
- **THEN** the output directory contains the manifest with the correct `bundle.sha256` and the bundle beside it, and `verify` on that directory succeeds

#### Scenario: Edited bundle fails verification
- **WHEN** the bundle in an unpacked output directory is edited after packing
- **THEN** `verify` fails with `package.hash-mismatch`

#### Scenario: Signed unpacked output
- **WHEN** the author runs `golpo-plugin pack --unpacked --sign`
- **THEN** the directory also contains a `signature` that `verify` checks against the canonical manifest

### Requirement: Signing key handling
`golpo-plugin keygen` SHALL create an ed25519 key pair whose private key file is readable only by the owner. The CLI MUST never print, log or embed a private key, and SHALL accept a key from a file or an environment secret for CI use.

#### Scenario: Private key permissions
- **WHEN** `keygen` writes a key pair
- **THEN** the private key file is created with owner-only permissions and the public key and key id are printed

#### Scenario: Key not echoed on failure
- **WHEN** signing fails because the manifest is invalid
- **THEN** the error output contains no private key material

#### Scenario: Missing key
- **WHEN** `sign` runs without a key file or environment secret
- **THEN** the command exits with an error that says how to provide a key

### Requirement: Local harness with the app's engine and limits
The harness SHALL run a plugin bundle in the same pinned QuickJS engine as the app, with the app's global allowlist, CPU, memory, call-duration and output-size limits read from one shared policy file, and with the same rules for returned values.

#### Scenario: Same limits as the app
- **WHEN** a test plugin loops forever inside `search`
- **THEN** the harness aborts the call with `plugin-fault` reason `cpu-limit` as the app does

#### Scenario: No ambient authority
- **WHEN** a test plugin reads `globalThis.fetch`, `require` or `process`
- **THEN** each is `undefined` in the harness

#### Scenario: Getter in a result is rejected
- **WHEN** a plugin returns an object with an accessor property
- **THEN** the harness rejects the result as the app does

### Requirement: Mock host with recorded HTTP fixtures
The mock host SHALL serve `host.fetch` from recorded fixtures (method, URL, relevant headers and body to response), SHALL fail the test on any request without a fixture, and SHALL provide a record mode that captures live responses with credentials and tokens redacted.

#### Scenario: Replay a fixture
- **WHEN** a plugin requests a URL that has a recorded fixture
- **THEN** it receives the recorded status, headers and body without network access

#### Scenario: Unmatched request fails the test
- **WHEN** a plugin requests a URL with no fixture
- **THEN** the test fails naming the request and no network connection is attempted

#### Scenario: Recording redacts secrets
- **WHEN** an author's own script records fixtures with the `record` option of `MockHost` and a live response has a `Set-Cookie` header and an `access_token` field
- **THEN** the saved fixture contains redaction markers instead of the values

### Requirement: Mock host enforces permissions like the app
The mock host SHALL enforce the manifest's network allowlist, the HTTPS rule, redirect re-checks, response limits and the absence of `host.secureStorage` without the permission, using the same shared test vectors as the app. It SHALL provide fake storage, secure storage and settings with the app's quotas, and a controllable clock.

#### Scenario: Undeclared domain refused
- **WHEN** a plugin allowed `example.org` fetches `https://other.example/`
- **THEN** the call rejects with `network` reason `domain-not-allowed`

#### Scenario: Storage quota
- **WHEN** a plugin writes more than 1 MB to `host.storage`
- **THEN** the call rejects with `plugin-fault` reason `storage-quota`

#### Scenario: Secure storage absent
- **WHEN** the manifest declares `secureStorage: false` and the plugin reads `host.secureStorage`
- **THEN** it is `undefined`

### Requirement: Conformance suite per capability
The SDK SHALL provide a conformance suite that runs against a plugin for each declared capability, checking entry-point presence, argument and result validation, error-taxonomy use, limits behaviour and item stability. Every first-party plugin SHALL pass it in `make check`.

#### Scenario: Passing plugin
- **WHEN** a plugin declaring `search` returns valid pages, stable ids and valid errors
- **THEN** the suite reports all search checks as passed

#### Scenario: Failing check names the rule
- **WHEN** a plugin throws a plain string from `search`
- **THEN** the suite fails the error-taxonomy check and explains that `host.PluginError` must be used

#### Scenario: Only declared capabilities are checked
- **WHEN** a metadata-only plugin is tested
- **THEN** no search, source or account checks are run

### Requirement: Author documentation is delivered with the SDK
The SDK package SHALL include the author documentation and the tested walkthrough. The content, structure and quality rules of that documentation (guides per capability, generated references, tested samples, coverage and lockstep checks) are defined by the `plugin-author-docs` capability and are not repeated here.

#### Scenario: Documentation ships in the package
- **WHEN** the SDK package contents are listed
- **THEN** the documentation defined by `plugin-author-docs` is present

### Requirement: SDK works offline and tracks API versions
After installation the CLI and harness SHALL work without network access. The SDK SHALL state the host API minor it targets, and the CLI SHALL warn when a manifest declares an `apiVersion` newer than the SDK supports.

#### Scenario: Offline build and test
- **WHEN** the machine has no network and an author runs build, test and pack
- **THEN** all three succeed

#### Scenario: Newer API minor warns
- **WHEN** the manifest declares `apiVersion` `1.9` and the SDK targets `1.0`
- **THEN** `validate` prints a warning that types for that version are unavailable
