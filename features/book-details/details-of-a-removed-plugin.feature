@book-details @widget
Feature: Details of a removed plugin
  The details a plugin filled stay when it is removed, unless the user asks to remove them too.

  @wip @MET-304
  Scenario: The details stay
    When the user removes a plugin that filled details and leaves the switch off
    Then the books keep those details

  @wip @MET-304
  Scenario: The details go with the plugin
    When the user removes a plugin that filled details of 3 books and turns the switch on
    Then its details and covers are gone from those 3 books, and values from the user and from the files are still there
