@plugin-package @domain
Feature: Package layout
  A plugin package is a single archive holding exactly a manifest, one bundle,
  an optional icon and an optional detached signature.

  @wip @PLG-107
  Scenario: Well-formed package is accepted for validation
    Given an archive with entries:
      | manifest.json |
      | plugin.js     |
      | icon.png      |
      | signature     |
    When the host reads the archive
    Then the package proceeds to manifest validation

  @wip @PLG-107
  Scenario: Extra executable entry is rejected
    Given a well-formed archive
    And the archive also contains the entry "lib/native.so"
    When the host reads the archive
    Then the host rejects the package with error "package.unexpected-entry" naming "lib/native.so"

  @wip @PLG-107
  Scenario: Path traversal entry is rejected
    Given a well-formed archive
    And the archive also contains the entry "../../manifest.json"
    When the host reads the archive
    Then the host rejects the package with error "package.unsafe-path"
    And nothing is written outside the staging area

  @wip @PLG-107
  Scenario: Decompression bomb is rejected
    Given a well-formed archive whose entries would expand beyond 5 MB
    When the host reads the archive
    Then the host stops extracting at the limit
    And the host rejects the package with error "package.too-large"
