# Spec Delta

## ADDED Requirements

### Requirement: Empty library mentions plugins when none is installed
When the library has no books and no plugin is installed, the empty state SHALL keep its import action first and SHALL also offer "Add a plugin", which opens Settings, Plugins. With a plugin installed, or while the plugin host is starting or could not start, it SHALL be unchanged.

#### Scenario: Empty library without plugins
- **WHEN** the library is opened with no books and no plugin installed
- **THEN** the empty state shows "Add audiobooks from your device, or add a plugin to find books online." with "Import audiobooks" and "Add a plugin"

#### Scenario: Empty library with a plugin installed
- **WHEN** the library is opened with no books and one plugin installed
- **THEN** the empty state offers only the import action

#### Scenario: Empty library when plugins could not start
- **WHEN** the plugin host could not start and the library has no books
- **THEN** the empty state offers the import action and shows no error
