@library-persistence @domain
Feature: Versioned schema with migrations
  The database schema is versioned and older data is migrated forward on launch
  without losing data. The recovery mode and update screens are in
  schema-migrations-ui.feature.

  @wip @LIB-107
  Scenario: Upgrade from previous schema
    Given a database at the previous schema version with books and positions
    When the new app version launches
    Then the schema is migrated and all books and positions are intact

  @wip @LIB-107
  Scenario: Migration backup
    When a migration is about to run
    Then a copy of the database is kept until the migration succeeds
