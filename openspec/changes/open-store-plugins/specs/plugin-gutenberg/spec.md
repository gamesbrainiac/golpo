# Spec Delta

## MODIFIED Requirements

### Requirement: Bundled in development builds and enabled by default
The plugin SHALL be bundled in every debug and profile build, and SHALL be installable or restorable without network access. The open edition SHALL seed it on first launch, enabled; the store edition SHALL offer it in Settings and install it only when the user chooses it. While the plugin's User-Agent contact is the placeholder, the bundling step SHALL mark its entry in the bundled index as a placeholder, so that a release build never lists it and the store edition does not offer it. The contact of the shipped plugin SHALL be Golpo's public GitHub page, `https://github.com/gamesbrainiac/golpo`, and SHALL never be an email address. A real contact SHALL be accepted only together with a fresh owner review of the access policy that names the same contact; otherwise the bundling step SHALL refuse the plugin.

#### Scenario: Fresh install has Gutenberg
- **WHEN** a development build of the open edition is launched for the first time
- **THEN** Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

#### Scenario: User removes then restores
- **WHEN** the user removes the plugin and taps "Restore built-in plugins" while offline
- **THEN** it is reinstalled from the app bundle and enabled

#### Scenario: Placeholder contact keeps Gutenberg out of release builds
- **GIVEN** the plugin's contact is the placeholder
- **WHEN** the bundling step packs the first-party plugins
- **THEN** the bundled index marks Project Gutenberg as a placeholder entry, a release build does not list it and a development build of the open edition still seeds it

#### Scenario: Real contact needs a fresh review
- **GIVEN** the plugin's contact is changed to a real address
- **WHEN** the access policy sign-off does not name that same contact
- **THEN** the bundling step refuses the plugin and bundles nothing

#### Scenario: Store edition offers Gutenberg
- **WHEN** a development build of the store edition is launched for the first time
- **THEN** Project Gutenberg is not installed and is offered in Settings, Plugins

#### Scenario: Signed contact lets release builds carry Gutenberg
- **GIVEN** the contact is Golpo's public GitHub page and the owner's sign-off names it
- **WHEN** the bundling step packs the first-party plugins with a production key
- **THEN** the bundled index does not mark Project Gutenberg as a placeholder and a release build lists it

#### Scenario: Email address as contact is refused
- **WHEN** the contact is an email address, even one that the sign-off names
- **THEN** the bundling step refuses the plugin and bundles nothing
