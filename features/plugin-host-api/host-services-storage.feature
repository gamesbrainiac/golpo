@plugin-host-api @domain
Feature: Private key-value storage
  host.storage keeps JSON values in a namespace private to the plugin, with
  a 1 MB quota.

  @wip @PLG-306
  Scenario: Value persists across restart
    Given the plugin is loaded
    When the plugin stores the key "lastPage" with the value "3"
    And the app restarts
    Then reading the key "lastPage" from storage resolves to "3"

  @wip @PLG-306
  Scenario: Namespaces are private
    Given plugin "a" has stored the key "lastPage"
    When plugin "b" reads the key "lastPage" from storage
    Then it receives null

  @wip @PLG-306
  Scenario: Quota exceeded
    Given a plugin whose storage holds data close to the 1 MB limit
    When a set would take its storage above 1 MB
    Then the call rejects with plugin-fault reason "storage-quota"
    And the existing data is unchanged
