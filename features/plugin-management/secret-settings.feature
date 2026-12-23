@plugin-management @widget
Feature: Secret settings
  A plugin can declare settings that hold a key. The detail screen shows only
  whether a key is set, the consent screens list the keys a plugin accepts, and
  removing or updating a plugin wipes the values it no longer declares.

  @wip @DBR-302
  Scenario: Setting a key
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the detail screen of "LibriVox" is open
    When the user opens "TorBox API key", pastes a key and taps Save
    Then the row "TorBox API key" shows "Set"
    And the next plugin call reads the key with host.settings.secret "torboxApiKey"

  @wip @DBR-302
  Scenario: The value is never shown again
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the secret setting "torboxApiKey" of "LibriVox" is set
    When the user opens the sheet of the secret "TorBox API key"
    Then the key field is empty and masked
    And the screen offers Replace and Remove

  @wip @DBR-302
  Scenario: Removing a key
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the secret setting "premiumizeApiKey" of "LibriVox" is set
    When the user taps Remove on "Premiumize API key" and confirms
    Then the row "Premiumize API key" shows "Not set"
    And the keychain entry of "premiumizeApiKey" is gone

  @wip @DBR-302
  Scenario: Blank value not saved
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the detail screen of "LibriVox" is open
    When the user opens "TorBox API key" and taps Save with an empty or all-space field
    Then nothing is stored for "torboxApiKey"
    And the sheet says "Enter a key or tap Cancel"

  @wip @DBR-302
  Scenario: Secret row accessibility
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the secret setting "torboxApiKey" of "LibriVox" is set
    And a screen reader is on
    When a screen reader focuses the "TorBox API key" row
    Then it announces "TorBox API key, Set, button" and never the value
    And the row is at least 44 pt tall
    And the row stays usable at 200% text size

  @wip @DBR-303
  Scenario: Consent lists secret settings
    Given a plugin declaring the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    When the consent screen is opened
    Then it lists "TorBox API key" and "Premiumize API key" under "Keys you can enter"

  @wip @DBR-305
  Scenario: Removal wipes secret settings
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the secret settings "torboxApiKey" and "premiumizeApiKey" of "LibriVox" are set
    When the user removes the plugin "LibriVox" in the app
    Then neither key remains in the keychain

  @wip @DBR-305
  Scenario: Update that drops a secret
    Given the plugin "LibriVox" declares the secret settings "torboxApiKey" labelled "TorBox API key" and "premiumizeApiKey" labelled "Premiumize API key"
    And the secret setting "premiumizeApiKey" of "LibriVox" is set
    When an update that no longer declares "premiumizeApiKey" is installed
    Then the stored value of "premiumizeApiKey" is deleted
