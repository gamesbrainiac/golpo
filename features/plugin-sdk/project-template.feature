@plugin-sdk @tooling
Feature: Project template
  The CLI creates a new plugin project that builds and passes its tests without edits
  and without network access.

  @wip @REF-110
  Scenario: Scaffold a search plugin
    Given an empty working directory
    When the author runs "golpo-plugin init org.example.books --capabilities search"
    Then the command succeeds
    And the project builds and its tests pass offline

  @wip @REF-110
  Scenario: Refuse to overwrite
    Given a non-empty directory "org.example.books" exists
    When the author runs "golpo-plugin init org.example.books --capabilities search"
    Then the command fails
    And the output names the directory "org.example.books"
    And the directory "org.example.books" is unchanged

  @wip @REF-110
  Scenario: Invalid id
    Given an empty working directory
    When the author runs "golpo-plugin init 'My Plugin' --capabilities search"
    Then the command fails
    And the output names "manifest.invalid-field" and "id"
    And no project directory was created
