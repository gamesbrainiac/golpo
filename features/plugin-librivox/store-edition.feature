@plugin-librivox @domain
Feature: LibriVox in the store edition
  The store edition installs no plugin at its first start. It offers
  LibriVox in Settings, and the user chooses.

  @wip @OSP-205
  Scenario: Store edition offers LibriVox
    Given a fresh installation of the store edition
    When the store edition launches
    Then LibriVox is offered and not installed
