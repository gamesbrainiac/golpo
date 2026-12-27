# Spec Delta

## MODIFIED Requirements

### Requirement: Bundled in development builds and enabled by default
The plugin SHALL be bundled in every debug and profile build as an example, and SHALL be installable or restorable there without network access. A development build of the open edition SHALL seed it on first launch, enabled; one of the store edition SHALL offer it in Settings and install it only when the user chooses it. No finished version of Golpo, of either edition, SHALL hold, list, offer or install the plugin from its bundle, by a fixed rule and whatever its contact, its access policy review or the signing key says: a release bundle SHALL leave it out, the owner's key SHALL never sign it, the check of the committed bundle SHALL refuse it once the app holds the owner's key, and a release build SHALL ignore it even if its package were there. Its id SHALL stay reserved for Golpo's own key. The plugin's User-Agent contact SHALL never be an email address.

#### Scenario: Fresh install has Gutenberg
- **WHEN** a development build of the open edition is launched for the first time
- **THEN** Project Gutenberg appears in Settings, Plugins as enabled, first-party, with the "Texts" capability chip

#### Scenario: User removes then restores
- **WHEN** the user of a development build removes the plugin and taps "Restore built-in plugins" while offline
- **THEN** it is reinstalled from the app bundle and enabled

#### Scenario: Development build of the store edition offers Gutenberg
- **WHEN** a development build of the store edition is launched for the first time
- **THEN** Project Gutenberg is not installed and is offered in Settings, Plugins

#### Scenario: Finished versions never hold Gutenberg
- **GIVEN** the contact is Golpo's public GitHub page, the access policy review is signed and the signing key counts as a production key
- **WHEN** the bundling step packs the plugins of a finished version
- **THEN** the bundle holds no Project Gutenberg package and its index does not list it

#### Scenario: Finished build ignores a Gutenberg package
- **GIVEN** a finished build whose bundle holds a signed Project Gutenberg package
- **WHEN** it is launched for the first time
- **THEN** Project Gutenberg is neither installed nor offered

#### Scenario: Email address as contact is refused
- **WHEN** the contact is an email address
- **THEN** the bundling step refuses the plugin and bundles nothing
