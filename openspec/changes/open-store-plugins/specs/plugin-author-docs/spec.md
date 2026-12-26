# Spec Delta

## MODIFIED Requirements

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
- **THEN** the guide shows attaching the signed `.golpo` package to a release, what address listeners paste, how listeners receive later releases as updates, and that both editions of the app install it

#### Scenario: Publishing as two plain files
- **WHEN** a reader looks up how to distribute a plugin from a repository without building a package archive
- **THEN** the guide shows committing or attaching `manifest.json` and the bundle file, with `bundle.sha256` filled in, to the same directory or release, what link or repository address listeners paste, that a missing signature makes the plugin unverified, and that both editions of the app offer this install path
