@downloads @domain
Feature: Transfers with any-website access
  A plugin allowed any website may hand out files on servers it cannot name. Every hop keeps the other rules, and a link that holds a key stays in its own domain.

  Scenario: File on an unlisted host
    Given a file on "x7.cdn-of-the-day.net" of a plugin allowed any website, with the header "Authorization"
    When the file's server redirects to "node-3.other-cdn.com"
    Then both hops are allowed
    And the header "Authorization" goes only to "x7.cdn-of-the-day.net"

  Scenario: Local targets refused with any-website access
    Given a file on "x7.cdn-of-the-day.net" of a plugin allowed any website, with the header "Authorization"
    When the file's server redirects to each of these addresses:
      | url                          |
      | http://example.net/f         |
      | https://printer/f            |
      | https://router.local/f       |
      | https://192.168.1.1/f        |
      | https://0x7f000001/f         |
      | https://[::1]/f              |
      | https://example.net:8443/f   |
      | https://u:p@example.net/f    |
      | https://nas.example.net/f    |
    Then every hop is refused and no connection is made to it

  Scenario: Secret link stays in its domain
    Given a secret file on "nexus-1.weur.tb-cdn.st" of a plugin allowed any website
    When that URL redirects to "example.net"
    Then the hop is refused before a request is sent
    And a redirect to "nexus-2.weur.tb-cdn.st" is followed
