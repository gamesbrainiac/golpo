# Spec Delta

## Purpose

Defines the plugin author documentation: a documentation source tree that builds to static HTML, a getting-started tutorial, an in-depth guide for every plugin capability (search, source, account, metadata, progress-sync, texts), a combined-capabilities guide, reference pages generated from the single source of truth, security, packaging and troubleshooting guidance, and the automated quality rules (tested samples, coverage, links, lockstep with the API, style, accessibility, offline use) that keep the documentation trustworthy.

## ADDED Requirements

### Requirement: Documentation source tree and static site
The documentation SHALL live as Markdown under `docs/plugins/`, be readable as plain Markdown in the repository, and build to static HTML with no server-side code. The build MUST fail on any Markdown error, missing page or unresolved include.

#### Scenario: Plain Markdown is readable
- **WHEN** a reader opens `docs/plugins/README.md` in a repository viewer
- **THEN** it lists every guide and reference page with working relative links

#### Scenario: Static build succeeds
- **WHEN** the docs build command runs in a clean checkout
- **THEN** a folder of static HTML is produced and the build exits successfully

#### Scenario: Broken include fails the build
- **WHEN** a page includes a sample file that does not exist
- **THEN** the build fails naming the page and the missing file

### Requirement: Getting-started tutorial
The documentation SHALL include a tutorial that takes an author from an empty machine to a signed, installed "hello search" plugin: install the SDK, scaffold with `golpo-plugin init`, implement `search`, test with the harness, build, generate a key, pack, sign, verify and install into the app. Every step MUST be a runnable command with its expected output shown.

#### Scenario: Tutorial commands run
- **WHEN** CI executes the tutorial's commands in a clean directory
- **THEN** each command succeeds and the resulting package passes `golpo-plugin verify`

#### Scenario: Stale expected output
- **WHEN** a command's real output no longer matches the output shown in the tutorial
- **THEN** the tutorial check fails naming the step

### Requirement: Per-capability guide structure
There SHALL be one in-depth guide for each capability: search, source, account, metadata, progress-sync and texts. Each guide MUST contain six sections: when to use it, the entry-point contract with field-by-field tables, a complete worked example plugin, error handling by host error code, testing with the SDK harness, and common mistakes.

#### Scenario: Guide has every section
- **WHEN** the structure check runs over the six capability guides
- **THEN** each has all six required sections and the check passes

#### Scenario: Missing section
- **WHEN** a guide has no common-mistakes section
- **THEN** the structure check fails naming the guide and the section

#### Scenario: Worked example is complete
- **WHEN** an author copies a guide's worked example into a new project and runs build and test
- **THEN** the plugin builds, passes its tests and passes the capability's conformance checks

### Requirement: Account guide
The account guide SHALL explain sign-in through `host.auth` (declared `permissions.signIn` domains, `host.auth.callbackUrl` as redirect, the warning unverified plugins get), secure-storage tokens, refresh and rotation, `getAccount` credits, the host confirmation rule (token passed to `acquire`, no money purchases), and balance monitoring. It MUST show signed-out, expired and revoked sessions with the host error codes.

#### Scenario: Confirmation rule is stated
- **WHEN** a reader looks up how to charge credits
- **THEN** the guide states that the host shows the confirmation and that money purchases are unsupported

#### Scenario: Callback address explained
- **WHEN** a reader looks up which redirect address to register with a store
- **THEN** the guide shows `host.auth.callbackUrl` and both flavour forms of the address

#### Scenario: Refresh example is tested
- **WHEN** the harness runs the guide's refresh example with an expired token fixture
- **THEN** the plugin refreshes once and the rotated token is stored before use

### Requirement: Source guide
The source guide SHALL explain download descriptors field by field (files, URLs, sizes, chapters), descriptor expiry and how to renew it, SHA-256 checksums and when to omit them, and encrypted content keys (`contentKey` algorithm, key and IV delivery, per-file IVs) including that the host performs decryption and that only the project's documented scheme is supported.

#### Scenario: Expiry guidance
- **WHEN** a reader looks up what happens when a download URL expires
- **THEN** the guide explains `expiresAt` and that the host asks the plugin for a fresh descriptor

#### Scenario: Content key example is tested
- **WHEN** the harness runs the guide's `contentKey` example
- **THEN** the returned descriptor passes the source conformance checks

### Requirement: Texts guide
The texts guide SHALL document `searchTexts(query, page)` and `getTextDownload(id, format)`, the formats `epub`, `mobi` and `txt`, and use the first-party Project Gutenberg plugin (`plugins/org.golpo.gutenberg`) as its worked example. It MUST state that DRM-protected ebooks are unsupported and that texts exist only as companions to audiobooks.

#### Scenario: Gutenberg is the example
- **WHEN** the structure check reads the texts guide
- **THEN** its worked example is the source of `plugins/org.golpo.gutenberg`, included from the repository and not copied

#### Scenario: Unsupported format error
- **WHEN** a reader looks up what to do when a requested format is not offered
- **THEN** the guide names the host error code to throw

### Requirement: Combined-capabilities guide
The documentation SHALL include a guide for a store-style plugin that uses search, account and source together, based on the mock-store plugin: the manifest, sign-in, search with availability, credit acquisition with host confirmation, protected download and session expiry across entry points.

#### Scenario: Based on the reference plugin
- **WHEN** the structure check reads the combined guide
- **THEN** its code is included from `plugins/org.golpo.mockstore` and not copied

#### Scenario: Fixture-only walkthrough
- **WHEN** the guide's commands are run against recorded fixtures
- **THEN** they pass without a running mock store or network access

### Requirement: Generated reference pages
The reference pages for the manifest, the host API, the entry points and the error codes SHALL be generated from the single source of truth (the manifest JSON schema and the TypeScript types in `packages/plugin_sdk/types/`). Generated pages MUST NOT be edited by hand and MUST be reproducible: CI fails when committed output differs from regeneration.

#### Scenario: Manifest reference is generated
- **WHEN** the manifest generator runs
- **THEN** every manifest field appears with its type, whether it is required, its limits and its description

#### Scenario: Hand edit detected
- **WHEN** a generated page is edited by hand
- **THEN** the drift check fails

#### Scenario: Error code reference
- **WHEN** the error code generator runs
- **THEN** each code (`auth-required`, `not-entitled`, `rate-limited`, `network`, `plugin-fault`) and each validation error code appears with its meaning and the host behaviour it triggers

### Requirement: Limits, permissions and trust levels reference
A generated reference SHALL list the CPU, memory, time and size limits from `packages/plugin_sdk/policy/limits.json`, every network, storage and secure-storage permission and its consent text, and the trust levels with what each allows.

#### Scenario: Limits come from the shared file
- **WHEN** a limit changes in `limits.json`
- **THEN** regeneration changes the page and the drift check fails until the new page is committed

#### Scenario: Trust levels explained
- **WHEN** a reader opens the page
- **THEN** it lists the two v1 trust levels, first-party and unverified, with how a plugin obtains each and what the user sees at install and at sign-in

### Requirement: Security, privacy and sandbox guidance
The documentation SHALL include guidance for authors on handling user data, tokens and logs (never log secrets, minimal permissions, declare only needed domains), and a page listing what the sandbox forbids (file system, native code, undeclared network, dynamic code evaluation, timers beyond limits) with the reason for each and the supported alternative.

#### Scenario: Each prohibition has a reason
- **WHEN** the sandbox page is checked
- **THEN** every forbidden capability lists a reason and an alternative

#### Scenario: Secret handling example
- **WHEN** a reader follows the token storage guidance
- **THEN** the example stores tokens through secure storage and logs only redacted values

### Requirement: Packaging, signing, versioning and publishing guide
The documentation SHALL cover the package layout, building, key generation and custody, signing and verifying, semantic versioning of plugins, host API version compatibility and what happens on an unsupported version, updating with permission changes and re-consent, distributing from a repository or a link (there is no registry in v1), and the review checklist an author MUST pass before publishing.

#### Scenario: Permission change on update
- **WHEN** a reader looks up adding a network domain in a new version
- **THEN** the guide explains that users are asked to consent again before the update applies

#### Scenario: Review checklist is checkable
- **WHEN** the checklist is read
- **THEN** each item names the command or observable check that proves it

#### Scenario: Publishing from a GitHub repository
- **WHEN** a reader looks up how to distribute a plugin from their own repository
- **THEN** the guide shows attaching the signed `.golpo` package to a release, what address listeners paste, how listeners receive later releases as updates, and that store builds only contain the bundled plugins

#### Scenario: Publishing as two plain files
- **WHEN** a reader looks up how to distribute a plugin from a repository without building a package archive
- **THEN** the guide shows committing or attaching `manifest.json` and the bundle file, with `bundle.sha256` filled in, to the same directory or release, what link or repository address listeners paste, that a missing signature makes the plugin unverified, and that store builds do not offer this install path

### Requirement: Debugging, troubleshooting and FAQ
The documentation SHALL include a debugging guide (reading plugin logs in the app and the harness, inspecting fixtures), a troubleshooting table of common validation failures keyed by error code with the fix for each, and an FAQ.

#### Scenario: Validation failure lookup
- **WHEN** `golpo-plugin validate` reports an error code
- **THEN** the troubleshooting page has an entry for that code with a fix

#### Scenario: Missing troubleshooting entry
- **WHEN** a validation error code has no troubleshooting entry
- **THEN** the coverage check fails naming the code

### Requirement: Code samples are tested
Every code and command sample in the documentation SHALL be extracted by a tool and compiled or run against the SDK harness in CI. Samples MUST be marked as runnable, type-check only, or illustrative, and illustrative samples MUST NOT contain plugin code.

#### Scenario: Broken sample fails CI
- **WHEN** a sample no longer type-checks against the SDK types
- **THEN** CI fails naming the page and line

#### Scenario: Unmarked sample
- **WHEN** a fenced code block has no sample mark
- **THEN** the docs check fails naming the page and line

### Requirement: Documentation coverage check
A coverage check SHALL fail CI unless every entry point, host function, manifest field and error code defined by the types and schema appears in the documentation.

#### Scenario: New host function undocumented
- **WHEN** a host function is added to the types without documentation
- **THEN** the coverage check fails naming the function

#### Scenario: Complete coverage
- **WHEN** everything is documented
- **THEN** the coverage check passes and prints the counts of covered items

### Requirement: Docs stay in lockstep with the API
Each guide SHALL state the host API version it targets. CI SHALL fail a pull request that changes `packages/plugin_sdk/types/`, the manifest schema or `limits.json` without changing `docs/plugins/`, and SHALL check all internal and external links.

#### Scenario: Types change without docs
- **WHEN** a pull request changes the types and no file under `docs/plugins/`
- **THEN** the lockstep check fails

#### Scenario: Version banner mismatch
- **WHEN** a guide states an API version other than the one the SDK targets without marking itself as for an older version
- **THEN** the docs check fails naming the guide

#### Scenario: Broken link
- **WHEN** a page links to a missing page or anchor
- **THEN** the link check fails naming the page and the link

### Requirement: Plain-language style and glossary
The documentation SHALL follow a written style rule (short sentences, active voice, one idea per paragraph, terms used consistently) enforced by an automated lint, and SHALL include a glossary defining every term of art (plugin, capability, manifest, descriptor, host API, sandbox, trust level, entry point, credit, content key).

#### Scenario: Style violation
- **WHEN** a page contains a sentence over the configured length limit
- **THEN** the style lint reports the page and sentence

#### Scenario: Term defined once
- **WHEN** a guide uses a glossary term
- **THEN** its first use links to the glossary entry

### Requirement: Accessible built documentation
The built HTML SHALL be accessible: semantic headings in order, a skip link, text alternatives for images, sufficient colour contrast in light and dark themes, keyboard navigation, readable at 200% zoom and on a phone-width screen, and code blocks that scroll without hiding page content.

#### Scenario: Automated accessibility check
- **WHEN** the accessibility checker runs over every built page
- **THEN** it reports no violations

#### Scenario: Image without alternative text
- **WHEN** a page contains an image without alternative text
- **THEN** the build fails naming the page

### Requirement: Offline documentation in the SDK package
The built documentation SHALL be shipped inside the SDK package and be openable offline, and `golpo-plugin docs` SHALL open or print its location without network access.

#### Scenario: Open docs offline
- **WHEN** an author with no network access runs `golpo-plugin docs`
- **THEN** the local documentation entry page location is printed or opened

#### Scenario: Package contains the docs
- **WHEN** the SDK package contents are listed
- **THEN** the built docs and the Markdown sources are present

### Requirement: Skill for agents that write a plugin
The SDK SHALL contain one skill for AI agents that write a Golpo plugin, with one source in the SDK package. The package SHALL ship it, `golpo-plugin init` SHALL place it in every new project for each supported agent tool, and the repository's own skill folders SHALL be generated from the source, with a check that fails when a copy differs. Every command the skill tells an agent to run SHALL be run by CI against a freshly created project, offline.

#### Scenario: Skill ships with the package and the project
- **WHEN** the SDK package contents are listed and a new plugin project is created
- **THEN** the package lists the skill and the project holds an identical copy of it for each agent tool

#### Scenario: Repository copy differs from the source
- **WHEN** a repository copy of the skill is edited and the mirror check runs
- **THEN** the check fails naming the copy and the command that regenerates it

#### Scenario: Skill commands are run
- **WHEN** CI executes the commands of the skill in a freshly created project with no network
- **THEN** each command succeeds

#### Scenario: Stale skill command
- **WHEN** a command in the skill names a command that the CLI does not have
- **THEN** the skill check fails naming the file and the line
