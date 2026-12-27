@plugin-sdk @tooling
Feature: Any-website access in the SDK
  The SDK judges the network permission "*" as the app does, and its mock host
  never reaches the real network.

  Scenario: Validate accepts any website on API 1.3
    Given a plugin project for API "1.3" with the network permission "*"
    When the author runs "golpo-plugin validate"
    Then the command succeeds

  Scenario: Validate refuses any website on API 1.2
    Given a plugin project for API "1.2" with the network permission "*"
    When the author runs "golpo-plugin validate"
    Then the command fails
    And the output names "manifest.invalid-permission" and "apiVersion 1.3"

  Scenario: Mock host answers an unlisted host from a fixture
    Given a test plugin whose "search" runs:
      """
      const response = await host.fetch('https://x7.cdn-of-the-day.net/file');
      host.log.info('fetched status=' + response.status + ' body=' + response.body);
      """
    And the project is for API "1.3" with the network permission "*"
    And a recorded fixture for "GET https://x7.cdn-of-the-day.net/file" answering 200 with the body "hello"
    When the harness calls "search"
    Then the plugin receives status 200 and body "hello"
    And no network connection was attempted

  Scenario: Unrecorded request still fails with any-website access
    Given a test plugin whose "search" runs:
      """
      await host.fetch('https://x7.cdn-of-the-day.net/other');
      """
    And the project is for API "1.3" with the network permission "*"
    When the harness calls "search"
    Then the test fails naming the request "GET https://x7.cdn-of-the-day.net/other"
    And no network connection was attempted
