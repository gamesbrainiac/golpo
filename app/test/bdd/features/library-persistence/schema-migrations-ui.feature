# Generated copy of features/library-persistence/schema-migrations-ui.feature - do not edit; run tools/bdd/sync-features.sh
@library-persistence @widget
Feature: Versioned schema with migrations, recovery screens
  The user is told what happened if the database cannot be used.

  @wip
  Scenario: Migration fails
    When a migration throws an error
    Then the original database is restored, the app starts in read-only recovery mode and the user is told what happened

  @wip
  Scenario: Newer database than app
    When the database is from a newer app version
    Then the app does not modify it and tells the user to update
