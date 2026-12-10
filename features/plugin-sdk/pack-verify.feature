@plugin-sdk @tooling
Feature: Pack, sign and verify
  golpo-plugin pack, sign and verify produce and check packages that satisfy the
  app's package layout and error codes.

  @wip @REF-109
  Scenario: Round trip
    Given a plugin project declaring the capabilities "search"
    And a generated signing key "dev.key"
    When the author successfully runs "golpo-plugin build"
    And the author successfully runs "golpo-plugin pack --out plugin.golpo"
    And the author successfully runs "golpo-plugin sign plugin.golpo --key dev.key"
    And the author runs "golpo-plugin verify plugin.golpo"
    Then the command succeeds
    And the output shows the key id and the bundle hash

  @wip @REF-109
  Scenario: Tampered package fails verification
    Given a plugin project declaring the capabilities "search"
    And a signed package "plugin.golpo"
    When one byte of the bundle in "plugin.golpo" is changed
    And the author runs "golpo-plugin verify plugin.golpo"
    Then the command fails
    And the output names "package.hash-mismatch"

  @wip @REF-109
  Scenario: Unsigned package
    Given a plugin project declaring the capabilities "search"
    And an unsigned package "plugin.golpo"
    When the author runs "golpo-plugin verify plugin.golpo"
    Then the command fails
    And the output reports the package as unsigned
    When the author runs "golpo-plugin verify plugin.golpo --allow-unsigned"
    Then the command succeeds
