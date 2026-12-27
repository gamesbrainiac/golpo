@locate-by-listening
Feature: Messages of the Text tab do not stay
  Deferred to LOC-604, which builds them; its own feature file takes the place of this one.

  @widget @wip @LOC-604
  Scenario: The reason goes by itself
    When "Find my place" does not find the place
    Then the reason is shown, is gone after a few seconds, and the ear keeps the not found state

  @widget @wip @LOC-604
  Scenario: Read the reason again
    Given the ear shows the not found state and the reason is gone
    When the listener presses the ear long
    Then the reason is shown again

  @widget @wip @LOC-604
  Scenario: A question stays
    When the language data for the text is missing
    Then the question about it stays until the listener answers it
