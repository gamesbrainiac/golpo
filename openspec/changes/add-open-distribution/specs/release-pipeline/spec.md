# Spec Delta

## Purpose

Defines the release pipeline: a tag-driven CircleCI workflow that builds the store and open artefacts only after every gate passes, produces changelog, checksums and signed provenance, ends with a plan the owner publishes by triggering a separate pipeline, publishes atomically to the public releases repository and can withdraw a release.

## ADDED Requirements

### Requirement: Tag-driven release
A release SHALL start only when a tag matching `v<major>.<minor>.<patch>` or `v<major>.<minor>.<patch>-rc.<n>` is pushed to the code repository. Pushes and pull requests SHALL NOT publish anything.

#### Scenario: Release tag starts the workflow
- **WHEN** tag `v1.4.0` is pushed
- **THEN** the release workflow starts for that tag

#### Scenario: Malformed tag
- **WHEN** a tag `release-1.4` is pushed
- **THEN** the release workflow does not run

#### Scenario: Tag not on the default branch
- **WHEN** a release tag points to a commit that is not on the default branch
- **THEN** the workflow fails before building

### Requirement: Version consistency
The tag, the application version in `pubspec.yaml`, the changelog heading and the computed version code SHALL agree. A mismatch SHALL stop the release before any artefact is built.

#### Scenario: Tag and pubspec agree
- **WHEN** tag `v1.4.0` is pushed and `pubspec.yaml` says 1.4.0
- **THEN** the version check passes

#### Scenario: Mismatch
- **WHEN** the tag says 1.4.0 and `pubspec.yaml` says 1.3.9
- **THEN** the workflow fails with a message naming both values and builds nothing

### Requirement: Gates must pass before any artefact is published
The workflow SHALL run the same quality gates as pull requests (format, analysis, tests, coverage, audit, secret scan) plus the full BDD suite, the traceability check and the flavour guard test on the tagged commit. A failing gate SHALL prevent publication.

#### Scenario: All gates green
- **WHEN** every gate passes
- **THEN** the workflow proceeds to build artefacts

#### Scenario: BDD scenario fails
- **WHEN** one BDD scenario fails on the tagged commit
- **THEN** no artefact is published and the failing scenario is named in the summary

#### Scenario: Deferred scenarios
- **WHEN** a scenario of a released capability is marked work in progress
- **THEN** the workflow fails

### Requirement: Changelog from Conventional Commits
The workflow SHALL generate the changelog and release notes from Conventional Commit messages since the previous release tag, grouping features, fixes, performance work and breaking changes, and omitting chore and test commits. A commit that does not follow the convention SHALL fail the release.

#### Scenario: Grouped notes
- **WHEN** commits include `feat:`, `fix:` and `chore:` messages
- **THEN** the notes list features and fixes in separate groups and omit chores

#### Scenario: Breaking change
- **WHEN** a commit carries a `!` or a `BREAKING CHANGE:` footer
- **THEN** the notes list it under breaking changes and the release requires a minor bump while the major version is 0 and a major bump otherwise

#### Scenario: Non-conforming commit
- **WHEN** a commit message since the last tag is not a Conventional Commit
- **THEN** the changelog step fails naming the commit

### Requirement: Store and open artefacts are built
For each tag the workflow SHALL build the store Android bundle and store iOS archive as private workflow artefacts, and the open signed APKs and unsigned IPA for public release. Store artefacts SHALL NOT be published to the public releases repository.

#### Scenario: All artefacts built
- **WHEN** the build jobs finish
- **THEN** the workflow holds store and open artefacts for both platforms

#### Scenario: Store artefact not public
- **WHEN** the publish step runs
- **THEN** only open-flavour files are attached to the public release

#### Scenario: Platform build fails
- **WHEN** the iOS build fails
- **THEN** nothing is published, including the Android assets

### Requirement: Android release builds run on the pinned CI container
Android release builds SHALL run in CircleCI's container executor from the pinned base image with the pinned toolchain (the same pin files as development; podman is for local builds only) and never with docker. iOS builds SHALL run on CircleCI's macOS executor outside containers.

#### Scenario: Build image is the pinned one
- **WHEN** the Android release job starts
- **THEN** it runs on the pinned executor image digest with the toolchain versions of the repository's pin files

#### Scenario: Docker is rejected
- **WHEN** a release workflow step invokes `docker`
- **THEN** the docker guard test fails

### Requirement: Artefact checksums
The workflow SHALL produce a `SHA256SUMS` file, computed after the APKs are signed, covering every public asset and SHALL verify each asset against it after upload to the release.

#### Scenario: Checksums cover all assets
- **WHEN** the file is read
- **THEN** every public asset appears once with its hash

#### Scenario: Post-upload mismatch
- **WHEN** a downloaded asset's hash differs from the file
- **THEN** the workflow fails and the release stays unpublished

### Requirement: Signed provenance
The workflow SHALL produce a provenance file naming the commit, tag, pipeline run, builder identity (executor image digest and the hashes of the toolchain pin files) and the hash of every asset, and SHALL sign the provenance file and `SHA256SUMS` with the release signing key, publishing the public key and signature files with the release.

#### Scenario: Provenance names the commit
- **WHEN** the provenance file is read
- **THEN** it names the tagged commit, the run and each asset hash

#### Scenario: Signature verifies
- **WHEN** a user verifies the signature with the published public key
- **THEN** verification succeeds

#### Scenario: Altered checksums
- **WHEN** `SHA256SUMS` is edited after signing
- **THEN** signature verification fails

### Requirement: Path to hosted attestations
The pipeline SHALL check on every release whether a hosted attestation (a GitHub artifact attestation, or another provider the owner has chosen) is available to the pipeline. While it is not, which is the case for GitHub attestations on CircleCI, provenance SHALL be signed with the owner-held release key. When one becomes available, the pipeline SHALL also publish an attestation for every asset, and the owner-held signature SHALL be kept until the owner removes it in a reviewed change.

#### Scenario: Attestations unavailable
- **WHEN** a release runs and attestations are not available for the repository
- **THEN** provenance is signed with the release key only and the release notes state how to verify it

#### Scenario: Attestations available
- **WHEN** a release runs and attestations are available
- **THEN** each asset has a hosted attestation as well as the release-key signature, and the release notes give both verification commands

#### Scenario: Attestation step fails
- **WHEN** attestations are available but creating one fails
- **THEN** nothing is published and the failure names the asset

### Requirement: Manual publish step
Publishing SHALL require the human owner to trigger a separate publish pipeline, with parameters naming the tag and the release run, after reading the plan summary, and to approve its approval job. The release run SHALL end after the build and prepare jobs, and the publish pipeline SHALL refuse any actor other than the owner before any secret is attached.

#### Scenario: Release run ends before publishing
- **WHEN** the builds and checks succeed
- **THEN** the release run ends with a plan summary and publishes nothing

#### Scenario: Owner does not publish
- **WHEN** the owner never triggers the publish pipeline
- **THEN** nothing is published

#### Scenario: Other actor refused
- **WHEN** an actor other than the owner triggers the publish pipeline
- **THEN** the run fails before reading any secret

#### Scenario: Plan summary
- **WHEN** the release run finishes
- **THEN** the summary lists version, asset names, hashes of the unsigned build outputs and the changelog, and says the final checksums are computed after signing

### Requirement: Secrets are scoped and never logged
Signing keys, passwords and the releases-repository token SHALL exist only as secrets of a CircleCI context attached only to the publish job of the publish pipeline, SHALL be available only to the steps that need them, SHALL be masked in logs, and the token SHALL be limited to the releases repository. Pipelines from forked pull requests SHALL NOT receive any secret.

#### Scenario: Secrets only in the publish run
- **WHEN** a build job runs in the release run
- **THEN** it cannot read the signing key or the token

#### Scenario: Token scope
- **WHEN** the token is used on the code repository
- **THEN** the request is refused

#### Scenario: Secret scan of logs
- **WHEN** the workflow logs are scanned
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
The owner SHALL be able to withdraw a version by one documented command or workflow: the release is returned to draft, its entry is removed from the source, and the previous stable release becomes the latest. Installed copies are not removed.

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
The workflow SHALL support a dry run, introduced with the first workflow, that performs every step except publication, against a pre-release tag or a manually triggered pipeline with the `dry_run` parameter, and reports what would be published.

#### Scenario: Dry run publishes nothing
- **WHEN** a dry run completes
- **THEN** the releases repository is unchanged and the summary lists the planned assets

### Requirement: Release documentation
`docs/releasing.md` SHALL explain how to cut a release, approve it, verify it, withdraw it, rotate the signing key and recover from a failed run, and every command in it SHALL run as written against a dry run.

#### Scenario: Documented dry run
- **WHEN** the documented dry-run commands are executed
- **THEN** they succeed

#### Scenario: Key loss section
- **WHEN** the document is read
- **THEN** it explains what loss of the signing key means for existing installs and what to do
