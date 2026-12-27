@plugin-host-api @domain
Feature: Requests with any-website access
  A plugin allowed any website may reach a host it does not name. Every other
  rule of a request stays: scheme, port, name, address, redirects, credentials.

  Scenario: Unlisted public host reached
    Given a plugin allowed to fetch from "*"
    When the plugin fetches "https://x7.cdn-of-the-day.net/file"
    Then the promise resolves with the response status, headers and body

  Scenario: Unsafe address forms refused with any-website access
    Given a plugin allowed to fetch from "*"
    When the plugin fetches each of these addresses:
      | url                            |
      | https://printer/               |
      | https://router.local/          |
      | https://localhost/             |
      | https://93.184.216.34/         |
      | https://0x7f000001/            |
      | https://[2606:4700::1111]/     |
      | https://user:pw@example.net/   |
      | https://example.net:8443/      |
    Then the promise rejects with network reason "domain-not-allowed"
    And no DNS lookup or connection is made

  Scenario: Plain HTTP refused with any-website access
    Given a plugin allowed to fetch from "*"
    When the plugin fetches "http://example.net/"
    Then the promise rejects with network reason "insecure-scheme"

  Scenario: Private address refused with any-website access
    Given a plugin allowed to fetch from "*"
    And the host name "nas.example.net" resolves to "192.168.1.1"
    When the plugin fetches "https://nas.example.net/"
    Then the promise rejects with network reason "address-not-allowed"
    And no connection is made

  Scenario: Redirect to an unlisted host drops credentials
    Given a plugin allowed to fetch from "*"
    And the server at "https://api.example.org/file" redirects to "https://x7.cdn-of-the-day.net/file"
    When the plugin fetches "https://api.example.org/file" with the header "Authorization" set to "Bearer abc"
    Then the redirected request carries no "Authorization" header

  Scenario: Redirect to a private address refused with any-website access
    Given a plugin allowed to fetch from "*"
    And the server at "https://api.example.org/file" redirects to "https://nas.example.net/file"
    And the host name "nas.example.net" resolves to "10.0.0.5"
    When the plugin fetches "https://api.example.org/file"
    Then the promise rejects with network reason "address-not-allowed"
    And "nas.example.net" receives no request

  Scenario: Sample at a private address refused
    Given a plugin allowed to fetch from "*"
    And the host name "nas.example.net" resolves to "192.168.1.1"
    When the app downloads the plugin's sample "https://nas.example.net/sample.mp3"
    Then the sample is unavailable
    And no connection is made
