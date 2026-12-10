@plugin-sdk @tooling
Feature: Mock host enforces permissions like the app
  The mock host applies the manifest's network allowlist and the app's storage
  quotas, with absent members where the app has none.

  @wip @REF-113
  Scenario: Undeclared domain refused
    Given a plugin project declaring the capabilities "search"
    And the manifest allows only the domain "example.org"
    And a test plugin whose "search" runs:
      """
      await host.fetch('https://other.example/');
      """
    When the harness calls "search"
    Then the call rejects with "network" reason "domain-not-allowed"

  @wip @REF-113
  Scenario: Storage quota
    Given a test plugin whose "search" runs:
      """
      await host.storage.set('big', 'x'.repeat(1024 * 1024 + 1));
      """
    When the harness calls "search"
    Then the call rejects with "plugin-fault" reason "storage-quota"

  @wip @REF-113
  Scenario: Secure storage absent
    Given a plugin project declaring the capabilities "search"
    And the manifest sets "permissions.secureStorage" to "false"
    And a test plugin whose "search" runs:
      """
      host.log.info('host.secureStorage=' + typeof host.secureStorage);
      """
    When the harness calls "search"
    Then the output names "host.secureStorage=undefined"
