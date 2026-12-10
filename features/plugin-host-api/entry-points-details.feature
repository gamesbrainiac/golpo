@plugin-host-api @domain
Feature: Details contract
  getDetails(id) returns the item fields plus optional extras; invalid optional
  fields are dropped and logged, and unknown ids are reported.

  @wip @PLG-423
  Scenario: Sample and size passed through
    Given a plugin allowed to fetch from "cdn.example.org"
    And the plugin's details carry the sample address "https://cdn.example.org/sample.mp3" and the size 412000000 bytes
    When the host requests the details of "B001"
    Then the host receives the sample address "https://cdn.example.org/sample.mp3"
    And the host receives the size 412000000 bytes

  @wip @PLG-423
  Scenario: Invalid sample dropped
    Given a plugin allowed to fetch from "cdn.example.org"
    And the plugin's details carry the sample address "https://evil.example/sample.mp3" and the size -5 bytes
    When the host requests the details of "B001"
    Then the host drops the sample address and the size
    And the host keeps the rest of the details
    And the dropped fields are logged to the plugin log

  @wip @PLG-414
  Scenario: Details for a credit book
    Given an account plugin whose details for "B001" have a description, chapters and the acquire method "credit"
    When the host requests the details of "B001"
    Then the host receives the description and the chapter list
    And the host receives the acquire methods "credit"

  @wip @PLG-414
  Scenario: Unknown id
    Given a plugin whose store no longer lists the id "B404"
    When the host requests the details of "B404"
    Then the plugin rejects with not-entitled reason "not-found"
    And the host shows the message "This title is no longer available"
