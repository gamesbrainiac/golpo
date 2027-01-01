@follow-the-audio @widget
Feature: Only a fitting text gets a map
  Mirrors the requirement "Only a fitting text gets a map" of the follow-the-audio spec.

  @wip @MAP-102
  Scenario: The text of another book
    When the linked text belongs to another book
    Then no map is kept, Golpo says that text and audio do not fit, and the estimate stays

  @wip @MAP-102
  Scenario: One long file without chapters
    When a book is one long file without chapters and its text has chapters
    Then the map leads to the right chapter of the text at every time
