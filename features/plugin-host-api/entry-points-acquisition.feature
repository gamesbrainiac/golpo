@plugin-host-api @domain
Feature: Host-confirmed acquisition
  The host calls acquire only after its own confirmation naming the title, the
  plugin and the exact credit cost; the only valid method is credit.

  @wip @PLG-423
  Scenario: Acquisition after confirmation
    Given an account plugin "Mock Store" offering "Dracula" with the id "B001" for 1 credit
    When the user confirms "Use 1 credit for Dracula from Mock Store"
    Then the host calls acquire with the id "B001", the method "credit" and a fresh confirmation token exactly once

  @wip @PLG-414
  Scenario: No confirmation, no call
    Given an account plugin "Mock Store" offering "Dracula" with the id "B001" for 1 credit
    When the user dismisses the confirmation sheet
    Then acquire is not called

  @wip @PLG-414
  Scenario: Retry requires a fresh confirmation
    Given an account plugin "Mock Store" offering "Dracula" with the id "B001" for 1 credit
    And an acquire call fails with network
    When the user taps "Try again"
    Then the host shows the confirmation again
    And the host calls acquire with a new confirmation token, never reusing the spent one

  @wip @PLG-414
  Scenario: Non-credit method rejected
    Given an account plugin "Mock Store" offering "Dracula" with the id "B001" for 1 credit
    When the host attempts acquire with the id "B001" and the method "purchase"
    Then the call is rejected as a plugin-fault
    And no spend is recorded

  @wip @PLG-414
  Scenario: Acquisition is never initiated from other entry points
    Given an account plugin "Mock Store" whose search claims "Dracula" became owned although it was not owned before
    When the host searches for the text "dracula" on the first page
    Then the host records no purchase and shows no spend
    And the title is treated as owned only after the account or the download confirms entitlement
