@plugin-sdk @tooling
Feature: Unpacked output
  golpo-plugin pack --unpacked writes the plugin as plain files (manifest, bundle and, when
  signing, a signature) that the app can install from a repository or a web folder, and verify
  accepts such a directory with the app's error codes.

  @wip @REF-119
  Scenario: Emit unpacked form with hash
    Given a plugin project declaring the capabilities "search"
    When the author successfully runs "golpo-plugin build"
    And the author successfully runs "golpo-plugin pack --unpacked --out unpacked"
    Then the directory "unpacked" holds exactly the files "manifest.json, plugin.js"
    And the manifest in "unpacked" carries the sha256 of the bundle beside it
    And the files in "unpacked" equal those of a package packed from the project
    When the author runs "golpo-plugin verify unpacked --allow-unsigned"
    Then the command succeeds

  @wip @REF-119
  Scenario: Edited bundle fails verification
    Given a plugin project declaring the capabilities "search"
    And an unpacked output "unpacked"
    When one byte of the bundle in the directory "unpacked" is changed
    And the author runs "golpo-plugin verify unpacked --allow-unsigned"
    Then the command fails
    And the output names "package.hash-mismatch"

  @wip @REF-119
  Scenario: Signed unpacked output
    Given a plugin project declaring the capabilities "search"
    And a generated signing key "dev.key"
    When the author successfully runs "golpo-plugin build"
    And the author successfully runs "golpo-plugin pack --unpacked --sign --key dev.key --out unpacked"
    Then the directory "unpacked" holds exactly the files "manifest.json, plugin.js, signature"
    And the files in "unpacked" equal those of a package signed with "dev.key"
    When the author runs "golpo-plugin verify unpacked"
    Then the command succeeds
    And the output shows the key id and the bundle hash
    When the manifest in "unpacked" is rewritten with different whitespace
    And the author runs "golpo-plugin verify unpacked"
    Then the command succeeds
    When a field of the manifest in "unpacked" is changed
    And the author runs "golpo-plugin verify unpacked"
    Then the command fails
    And the output names "package.bad-signature"
