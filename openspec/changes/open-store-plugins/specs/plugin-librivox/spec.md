# Spec Delta

## MODIFIED Requirements

### Requirement: Bundled and enabled by default
The LibriVox plugin SHALL be included in every app build, and SHALL be installable or restorable without network access. The open edition SHALL seed it on first launch, enabled; the store edition SHALL offer it in Settings and install it only when the user chooses it.

#### Scenario: Fresh install has LibriVox
- **WHEN** the open edition is launched for the first time
- **THEN** LibriVox appears in Settings, Plugins as enabled and first-party

#### Scenario: User disables then restores
- **WHEN** the user removes LibriVox and taps "Restore built-in plugins" while offline
- **THEN** LibriVox is reinstalled from the app bundle and enabled

#### Scenario: Store edition offers LibriVox
- **WHEN** the store edition is launched for the first time
- **THEN** LibriVox is not installed and is offered in Settings, Plugins
