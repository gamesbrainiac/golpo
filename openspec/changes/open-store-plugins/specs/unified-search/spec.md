# Spec Delta

## ADDED Requirements

### Requirement: Search without a search plugin says how to get one
When no installed and enabled plugin can search, the Search tab with an empty field and no recent searches SHALL say that it searches the library and SHALL offer "Add a plugin", which opens Settings, Plugins. While the plugin host is starting or could not start, the tab SHALL show its normal explanation without this offer.

#### Scenario: Search tab without plugins
- **WHEN** the user opens the Search tab with no plugin installed and no recent searches
- **THEN** it shows "Search looks in your library. Add a plugin to search catalogues too." and an "Add a plugin" button that opens Settings, Plugins

#### Scenario: Search tab when plugins could not start
- **WHEN** the plugin host could not start and the user opens the Search tab
- **THEN** the normal explanation is shown and searching the library works

#### Scenario: Add a plugin from Search is accessible
- **WHEN** a screen reader traverses the Search tab without plugins at 200% text size
- **THEN** it reads the explanation and announces "Add a plugin" as a button with a 44 pt target
