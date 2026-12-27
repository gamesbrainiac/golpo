@locate-by-listening @domain
Feature: The listener's own points win
  What the listener marked is never changed by what the device heard.

  @wip @LOC-501
  Scenario: Own point stays
    Given the listener marked 10:00 as paragraph 30
    When listening at 12:00 finds paragraph 25
    Then the listener's point is unchanged and the automatic one is not stored

  @wip @LOC-501
  Scenario: New own point beats an automatic one
    Given an automatic point at 12:00 for paragraph 40
    When the listener marks 11:00 as paragraph 50
    Then the listener's point is stored and the automatic one is gone
