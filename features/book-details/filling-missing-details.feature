@book-details @domain
Feature: Filling missing details
  A plugin's value only fills an empty field; it never replaces a value of the user or the file.

  @wip @MET-301
  Scenario: Only gaps are filled
    When a sure match offers a narrator and a publisher for a book whose narrator the user has edited
    Then the publisher is filled and the narrator stays

  @wip @MET-301
  Scenario: Another edition is not applied by itself
    When a match has the same title and author but a length more than 2 percent away from the audio
    Then nothing is filled and the match is offered for the user to choose

  @wip @MET-301
  Scenario: A cleared field stays empty
    Given a book whose description the user has cleared
    When a sure match offers a description
    Then the description stays empty

  @wip @MET-301
  Scenario: A source without lengths fills no narrator
    Given a book without an author and a narrator
    When a sure match without a length offers both
    Then the author is filled and the narrator is offered for the user to choose
