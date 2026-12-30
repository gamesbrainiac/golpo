@plugin-host-api @domain
Feature: Requests after the user allowed any website
  The user's choice widens the list of websites of one plugin. Every other rule
  of a request stays.

  @wip @NET-103
  Scenario: Unlisted host after the user allowed it
    Given two plugins that list only "api.example.org"
    And the user allowed the first one any website
    When each of them fetches "https://x7.cdn-of-the-day.net/file"
    Then the request of the first is made and that of the second is refused

  @wip @NET-103
  Scenario: Local targets stay refused after the user allowed any website
    Given a plugin that lists only "api.example.org" and that the user allowed any website
    When it fetches a private address, an IP literal and a plain HTTP address
    Then each of these requests is refused

  @wip @NET-103
  Scenario: Choice withdrawn
    Given a plugin that lists only "api.example.org" and that the user allowed any website
    When the user turns "Allow any website" off and the plugin fetches "https://x7.cdn-of-the-day.net/file"
    Then the promise rejects with network reason "domain-not-allowed"
