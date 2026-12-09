@library-persistence @domain
Feature: Feature-owned tables
  Other features register tables and migrations in the same ordered,
  pre-backed-up sequence, and a deleted book's rows in them are removed.

  @wip @LIB-117
  Scenario: Registered table migrates
    Given a feature registered a table at schema version 2
    When a version 1 database is opened
    Then the table is created by the same migration run and a failure restores the original database

  @wip @LIB-117
  Scenario: Book deletion cascades
    Given a feature table holds rows for a book
    When the book is deleted
    Then those rows no longer exist
