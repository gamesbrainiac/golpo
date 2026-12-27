@plugin-gutenberg @domain
Feature: Project Gutenberg in the store edition
  The store edition installs no plugin at its first start. It offers
  Project Gutenberg in Settings, and the user chooses.

  @wip @OSP-205
  Scenario: Store edition offers Gutenberg
    Given a fresh installation of the store edition
    When the store edition launches
    Then Project Gutenberg is offered and not installed
