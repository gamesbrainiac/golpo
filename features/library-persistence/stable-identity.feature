@library-persistence @domain
Feature: Stable book identity
  A book keeps its identifier through rename, move, relocation and restore.

  @wip @LIB-104
  Scenario: Identity survives rename and move
    When a book is renamed and moved to another folder
    Then its identifier and progress are unchanged

  @wip @LIB-112
  Scenario: Identity survives backup restore
    When a backup is restored
    Then books keep the identifiers they had when exported
