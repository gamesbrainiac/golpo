# Spec Delta

## MODIFIED Requirements

### Requirement: Bundled and enabled by default
The plugin SHALL be included in every build, and SHALL be installable or restorable offline. The open edition SHALL seed it on first launch, enabled; the store edition SHALL offer it in Settings and install it only when the user chooses it.

#### Scenario: Fresh install
- **WHEN** the open edition first launches
- **THEN** Open Library appears in Settings, Plugins as enabled and first-party

#### Scenario: Disabled plugin does no lookups
- **WHEN** the user disables Open Library and imports a book
- **THEN** no request is made to Open Library and the book keeps its embedded metadata

#### Scenario: Store edition offers Open Library
- **WHEN** the store edition is launched for the first time and a book is imported
- **THEN** Open Library is offered in Settings, Plugins and no request is made to it
