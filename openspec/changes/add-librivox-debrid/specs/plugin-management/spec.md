# Spec Delta

## ADDED Requirements

### Requirement: Secret setting rows
The plugin detail screen SHALL show each `secret` setting as a row with its label and the state "Not set" or "Set", never the value or any part of it. Tapping the row SHALL open a sheet with a masked text field that is never pre-filled, accepts paste, and offers Save and Cancel. A row that is set SHALL also offer Remove, with a confirmation that says "Downloads in progress keep using this key until they finish or are cancelled." A saved value SHALL be trimmed of surrounding white space, SHALL be at most 1024 characters, and SHALL be stored in the platform keychain. The field SHALL be excluded from autofill saving and from the keyboard's learning where the platform allows it.

#### Scenario: Setting a key
- **WHEN** the user opens "TorBox API key", pastes a key and taps Save
- **THEN** the row shows "Set" and the next plugin call reads the key with `host.settings.secret('torboxApiKey')`

#### Scenario: The value is never shown again
- **WHEN** the user opens the sheet of a secret that is set
- **THEN** the field is empty and masked, and the screen offers Replace and Remove

#### Scenario: Removing a key
- **WHEN** the user taps Remove on "Premiumize API key" and confirms
- **THEN** the row shows "Not set" and the keychain entry is gone

#### Scenario: Blank value not saved
- **WHEN** the user taps Save with an empty or all-space field
- **THEN** nothing is stored and the sheet says "Enter a key or tap Cancel"

#### Scenario: Secret row accessibility
- **WHEN** a screen reader focuses the "TorBox API key" row
- **THEN** it announces "TorBox API key, Set, button" and never the value, the row is at least 44 pt tall, and it stays usable at 200% text size

### Requirement: Consent and removal cover secret settings
The pre-install and update consent screens SHALL list each `secret` setting by label under "Keys you can enter", with the line "Stored in this device's keychain. Sent only by the plugin, to the hosts listed above." Removing the plugin SHALL delete every secret setting value of the plugin from the keychain, and an update that drops a secret setting SHALL delete its value.

#### Scenario: Consent lists secret settings
- **WHEN** the consent screen is shown for a plugin with secret settings `torboxApiKey` and `premiumizeApiKey`
- **THEN** it lists "TorBox API key" and "Premiumize API key" under "Keys you can enter"

#### Scenario: Removal wipes secret settings
- **WHEN** the user removes the LibriVox plugin after setting both keys
- **THEN** neither key remains in the keychain

#### Scenario: Update that drops a secret
- **WHEN** an update no longer declares `premiumizeApiKey`
- **THEN** the stored value of `premiumizeApiKey` is deleted when the update is installed
