@unified-search @domain
Feature: Per-source loading, error and sign-in states
  Every source reports its own state; one failing source never delays, hides or
  alters another.

  @wip @SRD-105
  Scenario: One plugin fails
    Given the enabled search plugin "Failing Store" that rejects with "plugin-fault"
    And the enabled search plugin "Fast Store"
    When the user searches "dracula"
    Then the section of "Failing Store" is an error naming "Failing Store" with the action "Try again"
    And the section of "Fast Store" holds results

  @wip @SRD-105
  Scenario: Rate limit is honoured
    Given the enabled search plugin "Limited Store" that is rate limited for 60 seconds
    When the user searches "dracula"
    Then the section of "Limited Store" shows "Try again in a minute"
    And the retry action of "Limited Store" is disabled
    And the plugin "Limited Store" receives no second search call within 60 seconds

  @wip @SRD-104
  Scenario: Retry affects one source
    Given the enabled search plugin "Failing Store" that rejects with "plugin-fault"
    And the enabled search plugin "Fast Store"
    And the user searched "dracula"
    When the user taps "Try again" in the section of "Failing Store"
    Then only the plugin "Failing Store" is queried again

  @wip @SRD-104
  Scenario: Slow source times out
    Given the enabled search plugin "Hanging Store" that never answers
    And the enabled search plugin "Fast Store"
    When the user searches "dracula"
    And 15 seconds pass on the search clock
    Then the section of "Hanging Store" shows "Taking too long" with the action "Try again"
    And the section of "Fast Store" holds results
