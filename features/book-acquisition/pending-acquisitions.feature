@book-acquisition @domain
Feature: Pending acquisitions
  A pending acquisition is checked with getDownload at growing intervals for up to
  2 minutes and never retried with acquire.

  @wip @SRD-207
  Scenario: Pending then owned
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "pending"
    And the getDownload call of "Mock Store" rejects with "not-entitled" until 20 seconds have passed
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    And 30 seconds pass on the acquisition clock
    Then the download of "Dracula" is enqueued
    And the acquisition audit log records "completed" for "Dracula"

  @wip @SRD-207
  Scenario: Still pending after two minutes
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "pending"
    And the getDownload call of "Mock Store" rejects with "not-entitled"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    And 121 seconds pass on the acquisition clock
    Then the detail message reads "Still waiting" with the action "Check again"
    And the plugin "Mock Store" receives exactly 1 acquire call

  @wip @SRD-207
  Scenario: Leave and return
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "pending"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit" and confirmed
    When the user leaves the details screen
    Then entitlement checking of "Dracula" continues in the background
    And the Downloads list shows "Dracula" as "Waiting for confirmation"
