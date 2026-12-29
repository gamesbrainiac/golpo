# Spec Delta

## Purpose

Defines the release pipeline: a release run (`make release-prepare`) that builds the store and open artefacts of a tag only after every gate passes, needs notes that the owner approved and ends with a plan, and a publish run (`make release-publish`) that only the owner starts, which signs, adds checksums and signed provenance and publishes atomically to the public releases repository and can withdraw a release.

## ADDED Requirements

### Requirement: Tag-driven release
A release SHALL start only when a tag matching `v<major>.<minor>.<patch>` or `v<major>.<minor>.<patch>-rc.<n>` of the code repository is named to the release run. A push, a tag or a pull request SHALL NOT start a release or publish anything by itself.

#### Scenario: Release run for a tag
- **WHEN** the release run is started for tag `v1.4.0`
- **THEN** it checks out and prepares exactly that tag

#### Scenario: Malformed tag
- **WHEN** the release run is started for tag `release-1.4`
- **THEN** it refuses the tag and builds nothing

#### Scenario: Tag not on the default branch
- **WHEN** a release tag points to a commit that is not on the default branch
- **THEN** the release run fails before building

### Requirement: Version consistency
The tag, the application version in `pubspec.yaml`, the changelog heading and the computed version code SHALL agree. A mismatch SHALL stop the release before any artefact is built.

#### Scenario: Tag and pubspec agree
- **WHEN** the release run is started for tag `v1.4.0` and `pubspec.yaml` says 1.4.0
- **THEN** the version check passes

#### Scenario: Mismatch
- **WHEN** the tag says 1.4.0 and `pubspec.yaml` says 1.3.9
- **THEN** the release run fails with a message naming both values and builds nothing

### Requirement: Gates must pass before any artefact is published
The release run SHALL run the full local gate (format, analysis, tests, the full BDD suite, traceability) plus coverage, the audit, the secret scan and the flavour guard test on the tagged commit. The test suites SHALL run on the developer machine, never on a hosted service. A failing gate SHALL prevent publication.

#### Scenario: All gates green
- **WHEN** every gate passes
- **THEN** the release run proceeds to build artefacts

#### Scenario: BDD scenario fails
- **WHEN** one BDD scenario fails on the tagged commit
- **THEN** no artefact is published and the failing scenario is named in the summary

#### Scenario: Deferred scenarios
- **WHEN** a scenario of a released capability is marked work in progress
- **THEN** the release run fails

### Requirement: Release notes drafted from commits and approved by the owner
A command (`make release-notes-draft`) SHALL draft the list of changes of a release from the commit messages since the last stable release tag (all commits when there is none). It SHALL sort them into breaking changes, new, fixed and other, leave out merge commits, `chore` and `test` commits, `docs(openspec)` commits and ticket numbers, and write a draft file that is marked as not approved. A message outside the Conventional Commit convention SHALL go to "other" and SHALL NOT fail the run. The draft is a starting point only: the lead rewrites it in plain language and the owner reads and corrects it, and only the owner approves it, by hand at a terminal. The release run (`make release-prepare`) SHALL refuse a notes file that is missing, not approved or changed after approval, and no tool SHALL approve notes by itself. Commit messages are untrusted text: the draft SHALL hold them as plain text with control characters removed, a limited length, and Markdown and `@mentions` made harmless, because the notes end on a public page.

#### Scenario: Grouped draft
- **WHEN** commits since the last stable release tag include `feat:`, `fix:` and `chore:` messages
- **THEN** the draft lists the feature and the fix in separate groups, omits the chore and is marked as not approved

#### Scenario: Breaking change flagged
- **WHEN** a commit carries a `!` or a `BREAKING CHANGE:` footer
- **THEN** the draft lists it under breaking changes and says which version bump it needs

#### Scenario: Breaking change while the major version is 0
- **WHEN** a commit is breaking and the last stable release is 0.x
- **THEN** the draft says the release needs at least a minor bump

#### Scenario: Breaking change after version 1
- **WHEN** a commit is breaking and the last stable release is 1.0.0 or later
- **THEN** the draft says the release needs a major bump

#### Scenario: Maintenance-only release
- **WHEN** only `chore`, `test`, `docs(openspec)` and merge commits came since the last stable release tag
- **THEN** the draft lists no change and says it is a maintenance release

#### Scenario: Message outside the convention
- **WHEN** a commit message since the last stable release tag is not a Conventional Commit
- **THEN** the draft lists it under other and the run succeeds

#### Scenario: Ticket numbers and merge commits left out
- **WHEN** a commit message holds a ticket number and a merge commit is in the range
- **THEN** the draft holds no ticket number and no merge commit

#### Scenario: Commit text made harmless
- **WHEN** a commit message holds control characters, Markdown, a link, an `@mention` or a very long text
- **THEN** the draft holds it as limited plain text that no page renders as a link, a mention or markup

#### Scenario: Draft refused
- **WHEN** the release run is given a notes file that is still a draft
- **THEN** it refuses, says the file is not approved and says that the owner reads it and approves it by hand

#### Scenario: Notes changed after approval
- **WHEN** the notes file is edited after the owner approved it
- **THEN** the release run refuses it and says the owner must approve it again

#### Scenario: Notes file missing
- **WHEN** the release run is given a notes file that does not exist
- **THEN** it refuses and says to make a draft with `make release-notes-draft`

#### Scenario: Approval needs the owner at a terminal
- **WHEN** the approval command runs without a terminal or without the owner typing the confirmation
- **THEN** it refuses and leaves the notes unapproved

### Requirement: Store and open artefacts are built
For each tag the release run SHALL build the store Android bundle and store iOS archive as private files, and the open signed APKs and unsigned IPA for public release. Store artefacts SHALL NOT be published to the public releases repository.

#### Scenario: All artefacts built
- **WHEN** the build steps finish
- **THEN** the release run holds store and open artefacts for both platforms

#### Scenario: Store artefact not public
- **WHEN** the publish step runs
- **THEN** only open-flavour files are attached to the public release

#### Scenario: Platform build fails
- **WHEN** the iOS build fails
- **THEN** nothing is published, including the Android assets

### Requirement: Release builds use the pinned toolchain
Android and iOS release builds SHALL use the toolchain versions of the repository's pin files (the same as development) and SHALL stop when an installed tool differs from its pin. No release step SHALL use docker.

#### Scenario: Toolchain is the pinned one
- **WHEN** a release build starts with a tool whose version differs from the repository's pin files
- **THEN** the build stops and names the tool, its version and the pinned version

#### Scenario: Docker is rejected
- **WHEN** a release step invokes `docker`
- **THEN** the docker guard test fails

### Requirement: Artefact checksums
The publish run SHALL produce a `SHA256SUMS` file, computed after the APKs are signed, covering every public asset and SHALL verify each asset against it after upload to the release.

#### Scenario: Checksums cover all assets
- **WHEN** the file is read
- **THEN** every public asset appears once with its hash

#### Scenario: Post-upload mismatch
- **WHEN** a downloaded asset's hash differs from the file
- **THEN** the publish run fails and the release stays unpublished

### Requirement: Signed provenance
The publish run SHALL produce a provenance file naming the commit, tag, release run, builder identity (the toolchain versions and the hashes of the pin files) and the hash of every asset, and SHALL sign the provenance file and `SHA256SUMS` with the release signing key, publishing the public key and signature files with the release.

#### Scenario: Provenance names the commit
- **WHEN** the provenance file is read
- **THEN** it names the tagged commit, the run and each asset hash

#### Scenario: Signature verifies
- **WHEN** a user verifies the signature with the published public key
- **THEN** verification succeeds

#### Scenario: Altered checksums
- **WHEN** `SHA256SUMS` is edited after signing
- **THEN** signature verification fails

### Requirement: Seam for hosted attestations
A release SHALL ship SHA-256 checksums and signatures only: no hosted build attestation is produced for now (owner decision of 2026-12-23). The publish run SHALL call one attestation hook between signing and publishing, `tools/release/attest.mjs` exporting `attest(assets)`, which returns no records in this version, so that a hosted attestation can be added later without changing the pipeline's shape.

#### Scenario: Release ships checksums and signatures only
- **WHEN** a release runs
- **THEN** every asset is listed in `SHA256SUMS`, the checksums and provenance are signed with the release key, no hosted attestation is published, and the release notes state how to verify the signatures

#### Scenario: Attestation hook is a seam
- **WHEN** the attestation hook returns no records
- **THEN** the release publishes unchanged, with the same asset list and checksums as before the call

#### Scenario: Attestation step fails
- **WHEN** the attestation hook throws for an asset
- **THEN** nothing is published and the failure names the asset

### Requirement: Manual publish step
Publishing SHALL require the human owner to start a separate publish run for the tag after reading the plan summary, and to confirm it by typing the tag. The release run SHALL end after the build and plan steps, and the publish run SHALL refuse any account other than the owner's before it reads any secret.

#### Scenario: Release run ends before publishing
- **WHEN** the builds and checks succeed
- **THEN** the release run ends with a plan summary and publishes nothing

#### Scenario: Owner does not publish
- **WHEN** the owner never starts the publish run
- **THEN** nothing is published

#### Scenario: Other actor refused
- **WHEN** an account other than the owner's starts the publish run
- **THEN** the run fails before reading any secret

#### Scenario: Plan summary
- **WHEN** the release run finishes
- **THEN** the summary lists version, asset names, hashes of the unsigned build outputs and the approved release notes, and says the final checksums are computed after signing

### Requirement: Secrets are scoped and never logged
Signing keys, passwords and the releases-repository token SHALL be held only by the owner, SHALL NOT be stored in the repository or on a hosted CI service, SHALL be read only by the steps of the publish and withdrawal runs that need them, SHALL be masked in logs, and the token SHALL be limited to the releases repository.

#### Scenario: Secrets only in the publish run
- **WHEN** a build step runs in the release run
- **THEN** it cannot read the signing key or the token

#### Scenario: Token scope
- **WHEN** the token is used on the code repository
- **THEN** the request is refused

#### Scenario: Secret scan of logs
- **WHEN** the logs of a release and a publish run are scanned
- **THEN** no secret value appears

### Requirement: Atomic publication
Publication SHALL create the release as a draft, upload all assets, verify them, then publish the release and update `altstore/source.json` as the last step. Consumers SHALL NOT see a published release without all assets, nor a source entry without its IPA.

#### Scenario: Complete publication
- **WHEN** every step succeeds
- **THEN** the release is public with all assets and the source lists the new version

#### Scenario: Upload fails midway
- **WHEN** one asset upload fails
- **THEN** the draft is deleted and neither release nor source changes

#### Scenario: Source update fails
- **WHEN** the source commit fails after the release is published
- **THEN** the release is returned to draft and the source is left unchanged

### Requirement: Rollback by withdrawal
The owner SHALL be able to withdraw a version by one documented command: the release is returned to draft, its entry is removed from the source, and the previous stable release becomes the latest. Installed copies are not removed.

#### Scenario: Withdraw a release
- **WHEN** the owner withdraws version 1.4.0
- **THEN** the repository's latest release is 1.3.2 and the source's newest entry is 1.3.2

#### Scenario: Withdraw the only release
- **WHEN** the owner withdraws the only published release
- **THEN** the repository has no latest release, the source lists no versions and the app announces nothing

#### Scenario: Withdraw is idempotent
- **WHEN** withdrawal runs twice
- **THEN** the second run changes nothing and reports success

#### Scenario: Update check after withdrawal
- **WHEN** the app checks after withdrawal
- **THEN** it does not announce version 1.4.0

### Requirement: Dry run
The release run SHALL support a dry run, from its first step on, against a pre-release tag or a branch without a tag, that performs every step except signing and publication and reports what would be published.

#### Scenario: Dry run publishes nothing
- **WHEN** a dry run completes
- **THEN** the releases repository is unchanged and the summary lists the planned assets

### Requirement: Release documentation
`docs/releasing.md` SHALL explain how to cut a release, publish it, verify it, withdraw it, rotate the signing key and recover from a failed run, and every command in it SHALL run as written against a dry run.

#### Scenario: Documented dry run
- **WHEN** the documented dry-run commands are executed
- **THEN** they succeed

#### Scenario: Key loss section
- **WHEN** the document is read
- **THEN** it explains what loss of the signing key means for existing installs and what to do
