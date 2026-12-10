@mock-store @tooling
Feature: Plugin package endpoint
  The mock store serves the signed reference plugin package, packed and unpacked,
  so development builds install it by link.

  @wip @REF-413
  Scenario: Package served for a link install
    Given the mock store is running with its seed data
    When an open-flavour development build installs from "/plugins/org.golpo.mockstore.golpo"
    Then the package downloads, its hash and development signature verify, and the consent screen shows it as unverified

  @wip @REF-413
  Scenario: Unpacked form served
    Given the mock store is running with its seed data
    When a development build installs from "/plugins/org.golpo.mockstore/manifest.json"
    Then the bundle and signature beside it are found and the consent screen is shown
