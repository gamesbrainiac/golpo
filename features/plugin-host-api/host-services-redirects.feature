@plugin-host-api @domain
Feature: Fetch redirect and address safety
  Every redirect hop and every resolved address is checked, and credentials
  never follow a redirect to another host.

  @wip @PLG-303
  Scenario: Redirect off the allowlist is blocked
    Given a plugin allowed to fetch from "example.org"
    And the server at "https://example.org/start" redirects to "https://tracker.example/"
    When the plugin fetches "https://example.org/start"
    Then the promise rejects with network reason "domain-not-allowed"
    And "tracker.example" is not contacted

  @wip @PLG-303
  Scenario: DNS rebinding to a private address is blocked
    Given a plugin allowed to fetch from "example.org"
    And the host name "example.org" resolves to "10.0.0.5"
    When the plugin fetches "https://example.org/"
    Then the promise rejects with network reason "address-not-allowed"

  @wip @PLG-313
  Scenario: Embedded private address is blocked
    Given a plugin allowed to fetch from "example.org"
    And the host name "example.org" resolves only to "::ffff:127.0.0.1" or "64:ff9b::a00:5"
    When the plugin fetches "https://example.org/"
    Then the promise rejects with network reason "address-not-allowed"
    And no connection is made

  @wip @PLG-313
  Scenario: Authorization is not forwarded to another host
    Given a plugin allowed to fetch from "api.example.org" and "cdn.example.org"
    And the server at "https://api.example.org/file" redirects to "https://cdn.example.org/file"
    When the plugin fetches "https://api.example.org/file" with the header "Authorization" set to "Bearer abc"
    Then the redirected request carries no "Authorization" header
