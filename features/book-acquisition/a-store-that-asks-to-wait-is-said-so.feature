@book-acquisition @domain
Feature: A store that asks to wait is said so
  A refused spend that came with a waiting time carries it, so the screen can say
  how long and keep "Try again" off until then. The waiting time is never trusted,
  and "Try again" always asks for a new confirmation.

  Scenario: A refused spend with a waiting time
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "rate-limited" and asks to wait 40 seconds
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "The plugin is busy. Try again in a moment."
    And the refusal asks to wait 40 seconds
    And the plugin "Mock Store" receives exactly 1 acquire call

  Scenario: Try again after the wait asks anew
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "rate-limited" and asks to wait 40 seconds
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit" and confirmed
    When 40 seconds pass on the acquisition clock
    And the user taps "Try again"
    Then the confirmation is shown for "Dracula" from "Mock Store" costing 1 credit
    And the next acquire call uses a different token than the first

  Scenario: A waiting time that cannot be believed
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "rate-limited" and asks to wait 99999999 seconds
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "The plugin is busy. Try again in a moment."
    And the refusal asks to wait no time
