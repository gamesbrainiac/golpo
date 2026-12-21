@downloads @domain
Feature: Transfer network security
  Every request and redirect is HTTPS to an allowlisted, public host; plugin-supplied names never become paths.

  @wip @SRD-307
  Scenario: Redirect off allowlist
    Given a download manager with a fake transfer engine
    And a file URL redirects to a domain the plugin did not declare
    When the transfer runs
    Then the redirect is not followed
    And the entry shows "Needs attention: Blocked an unsafe link"

  @wip @SRD-307
  Scenario: Private address refused
    Given a download manager with a fake transfer engine
    And an allowlisted host name resolves to a private address
    When the transfer runs
    Then no connection is made to the private address

  @wip @SRD-307
  Scenario: Headers stay on their host
    Given a download manager with a fake transfer engine
    And the descriptor carries the header "Authorization"
    And a redirect crosses to another allowlisted host
    When the transfer follows the redirect
    Then the header "Authorization" is not sent to the new host

  @wip @SRD-307
  Scenario: Hostile file name
    Given a download manager with a fake transfer engine
    And a descriptor suggests the file name "../../library.db"
    When the file is downloaded
    Then the file is stored under a host-generated name inside the downloads directory
