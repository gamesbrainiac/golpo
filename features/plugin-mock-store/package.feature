@plugin-mock-store @tooling
Feature: Mock store plugin package, permissions and distribution
  The reference plugin org.golpo.mockstore declares search, source and account,
  reaches only mock-store.golpo.test, uses secure storage, stays out of release
  builds and installs by link from the mock store as an unverified plugin.

  @wip @REF-502
  Scenario: Manifest validates
    Given the mock store plugin is loaded on the harness
    When the package is validated by the app and the SDK
    Then both accept it with capabilities search, source and account and secure storage declared

  @wip @REF-515
  Scenario: Not in release builds
    Given the mock store plugin is loaded on the harness
    When a release build lists bundled plugins
    Then the mock store plugin is absent

  @wip @REF-515
  Scenario: Installed by link from the mock store
    Given the mock store plugin is loaded on the harness
    When an open-flavour development build installs the plugin from the mock store's package link
    Then the consent sheet shows the domain, the sign-in domain, secure storage access, the unverified trust level and the strong account warning, and installation succeeds after the risk tick
