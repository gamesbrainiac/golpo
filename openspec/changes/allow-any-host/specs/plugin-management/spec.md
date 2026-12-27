# Spec Delta

## ADDED Requirements

### Requirement: Any-website access is stated plainly
For a plugin whose network permissions hold `*`, the install, update and detail screens SHALL show "Can contact any website" and explain that it can send what the user types into it to any site. The explanation SHALL name keys only when the plugin declares a secret setting or secure storage. Named hosts beside `*` SHALL still be listed. The line SHALL be prominent on the install and update screens, and the wording SHALL be the same in every edition.

#### Scenario: Consent says any website
- **WHEN** the consent screen opens for a plugin that declares the network domains `*` and `api.example.org` and no key
- **THEN** it shows "Can contact any website" with the explanation without keys, and it lists `api.example.org`

#### Scenario: Consent names keys with any-website access
- **WHEN** the consent screen opens for a plugin that declares the network domain `*` and a secret setting
- **THEN** the explanation says "including keys you enter", and no text says that keys go only to listed hosts

#### Scenario: Detail screen says any website
- **WHEN** the detail screen of a plugin with the network domain `*` is opened
- **THEN** its access list shows "Can contact any website" with the explanation

#### Scenario: Any-website line is accessible
- **WHEN** the system text size is 200 percent and a screen reader reads the consent screen of such a plugin
- **THEN** the line and its explanation are read as one item and wrap without being cut

### Requirement: Consent for a change of any-website access
An update that adds `*` to the network permissions MUST wait for the user's consent. An update that only removes it SHALL need none. This holds for a built-in plugin too: when an app update ships a version that adds `*`, the installed version MUST stay in use, and the plugin's screen SHALL offer the newer version in every edition until the user approves it. The update SHALL keep the plugin's data, settings and keys.

#### Scenario: Update that adds any website asks again
- **WHEN** an update adds the network domain `*`
- **THEN** the user must approve a screen that shows "Can contact any website" before the update is installed

#### Scenario: Update that drops any website needs no consent
- **WHEN** an update replaces the network domain `*` with `api.example.org`
- **THEN** the update can be applied with a single confirmation and no permission step

#### Scenario: Built-in plugin that adds any website waits for the user
- **WHEN** an app update ships a version of an installed built-in plugin that adds the network domain `*`
- **THEN** the older version stays installed and enabled, and the app offers the newer version

#### Scenario: Approved built-in update keeps settings and keys
- **WHEN** the user approves that update on the screen that shows the new access
- **THEN** the newer version is installed and enabled, and the settings and keys the user entered are kept
