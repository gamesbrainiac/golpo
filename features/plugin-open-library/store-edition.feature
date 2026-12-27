@plugin-open-library @domain
Feature: Open Library in the store edition
  The store edition installs no plugin at its first start. It offers
  Open Library in Settings, and a plugin that is not installed is never asked
  about an imported book.

  @wip @OSP-205
  Scenario: Store edition offers Open Library
    Given the store edition was launched for the first time
    When a book is imported into the store edition
    Then Open Library is not installed and is offered
    And no request is made to Open Library from the store edition
