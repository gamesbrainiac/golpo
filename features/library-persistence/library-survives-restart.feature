@library-persistence @domain
Feature: Library survives restart
  Books, folders, order, metadata edits, progress and finished state are
  identical after the app is closed and reopened.

  @wip @LIB-104
  Scenario: Restart keeps the library
    Given a library with nested folders and edited titles
    When the app is force-quit and relaunched
    Then the same structure, titles and order are shown

  @wip @LIB-104
  Scenario: Crash during write
    When the app is killed while a library change is being saved
    Then on relaunch the library reflects either the whole change or none of it
