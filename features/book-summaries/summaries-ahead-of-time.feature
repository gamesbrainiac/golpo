@book-summaries
Feature: Summaries ahead of time
  If switched on, Golpo summarises finished chapters while the device charges on an unmetered network. It is off by default.

  @wip @SUM-402 @domain
  Scenario: A recap after a long break
    Given the switch is on and chapters 1 to 5 were summarised while charging
    When the user asks for the story so far
    Then the story so far up to chapter 5 is made from the stored summaries

  @wip @SUM-402 @domain
  Scenario: Not while on battery
    When the device is not charging
    Then no summary is made ahead of time
