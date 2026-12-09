@library-persistence @domain
Feature: Library scales to large collections
  The library list loads without reading every book into memory.

  @wip @LIB-114
  Scenario: Large library opens
    Given a library of 5000 books
    When the Library tab is opened
    Then the first screen of rows is shown within one second and scrolling is smooth

  @wip @LIB-114
  Scenario: Search on a large library
    When the user searches in a library of 5000 books
    Then results update without blocking typing
