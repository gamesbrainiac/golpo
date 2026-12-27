@plugin-management @domain
Feature: A fresh install inherits no stored secrets
  Some platforms keep keychain items when the app is deleted. A plugin that is
  installed afresh never reads what an earlier installation stored under its
  id.

  @wip @OSP-105
  Scenario: Leftover key from an earlier installation
    Given the platform keychain still holds a key of "org.example.store" from a deleted installation of the app
    When the user installs a plugin with the id "org.example.store"
    Then the plugin "org.example.store" finds no stored key
