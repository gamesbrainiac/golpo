@build-flavours @domain
Feature: Library backup is the migration path
  A backup carries library metadata, progress, bookmarks and settings, never
  secrets, and imports across flavours.

  @wip @OPN-114
  Scenario: Move from store to open
    Given a backup exported in the store flavour
    When it is imported in the open flavour
    Then the library appears in the open flavour
    And the progress and bookmarks appear in the open flavour

  @wip @OPN-114
  Scenario: Secrets are not exported
    Given a backup exported by a library with a signed-in plugin
    When the backup is inspected
    Then it contains no plugin secrets, tokens or content keys
    And the plugin asks the user to sign in again

  @wip @OPN-114
  Scenario: Backup from a newer version
    Given a backup made by a newer app version
    When the backup is imported
    Then the import is refused with a message to update the app
