@plugin-host-api @domain
Feature: Fetch limits and isolation
  Responses are size-limited, cookies are private to each plugin and a
  missing connection fails cleanly.

  @wip @PLG-304
  Scenario: Oversized response is cut off
    Given a plugin allowed to fetch from "example.org"
    And an allowed server streams a 50 MB body
    When the plugin fetches "https://example.org/big"
    Then the host stops reading at 10 MB
    And the promise rejects with network reason "response-too-large"

  @wip @PLG-305
  Scenario: Cookies are not shared between plugins
    Given plugin "a" and plugin "b" are both allowed to fetch from "example.org"
    And plugin "a" is sent a cookie by "example.org"
    When plugin "b" fetches "https://example.org/"
    Then the request from plugin "b" carries no cookie from plugin "a"

  @wip @PLG-304
  Scenario: Offline fetch fails cleanly
    Given a plugin allowed to fetch from "example.org"
    And the device has no connectivity
    When the plugin fetches "https://example.org/"
    Then the promise rejects promptly with network reason "offline"
