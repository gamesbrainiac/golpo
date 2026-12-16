@plugin-gutenberg @tooling
Feature: Gutenberg tests run offline
  The plugin's tests need no network: the generator is tested on a small
  catalogue sample and search and descriptors on the shipped index.

  @wip @TXT-413
  Scenario: Tests run offline
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg plugin tests run on a machine without network
    Then all Gutenberg tests pass and none of them attempts a request
