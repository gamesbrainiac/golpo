@book-acquisition @domain
Feature: Uncertain outcome after confirmation
  A confirmed acquire call that fails without an answer is recorded as unknown,
  the account is refreshed and any retry carries a warning.

  Scenario: Timeout after confirm
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" exceeds its deadline
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the acquisition audit log records "unknown" for "Dracula"
    And the balance of "Mock Store" is refreshed
    And the detail message reads "We could not confirm whether this went through"

  Scenario: Plugin removed or turned off during the spend
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And "Mock Store" is turned off while its acquire call runs
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the acquisition audit log records "unknown" for "Dracula"
    And the detail message reads "We could not confirm whether this went through"
    When the user taps "Try again"
    Then the confirmation adds the warning "You may already have been charged. Check your account first."

  Scenario: Balance shows a spend
    Given the enabled account plugin "Mock Store" using the fixture "drifting-store"
    And the acquire call of "Mock Store" exceeds its deadline
    And the balance of "Mock Store" is 3 credits before the user opened "Dracula"
    And the refreshed balance of "Mock Store" is 2 credits
    And the getDownload call of "Mock Store" succeeds with a valid descriptor
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the host treats "Dracula" as owned
    And the download of "Dracula" starts without a second spend

  Scenario: Retry warns of duplicate risk
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" exceeds its deadline
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit" and confirmed
    When the user taps "Try again"
    Then the confirmation adds the warning "You may already have been charged. Check your account first."

  Scenario: Offline at confirm
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the device is offline
    When the user taps "Use 1 credit"
    Then no confirmation is shown
    And the detail message reads "You are offline"
    And the acquisition audit log has no attempt for "Dracula"
