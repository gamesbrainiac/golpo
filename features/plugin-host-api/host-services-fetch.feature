@plugin-host-api @domain
Feature: Allowlisted fetch
  host.fetch only reaches HTTPS hosts that the plugin declared, and refuses
  anything else before any connection is made.

  @wip @PLG-304
  Scenario: Allowed domain succeeds
    Given a plugin allowed to fetch from "librivox.org"
    When the plugin fetches "https://librivox.org/api/feed/audiobooks?title=dracula"
    Then the promise resolves with the response status, headers and body

  @wip @PLG-304
  Scenario: Undeclared domain is refused
    Given a plugin allowed to fetch from "librivox.org"
    When the plugin fetches "https://evil.example/collect?d=1"
    Then the promise rejects with network reason "domain-not-allowed"
    And no DNS lookup or connection is made

  @wip @PLG-304
  Scenario: Plain HTTP is refused
    Given a plugin allowed to fetch from "librivox.org"
    When the plugin fetches "http://librivox.org/"
    Then the promise rejects with network reason "insecure-scheme"
