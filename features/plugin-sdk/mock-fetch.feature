@plugin-sdk @tooling
Feature: Mock host with recorded HTTP fixtures
  The mock host answers host.fetch from recorded fixtures, fails on anything
  unrecorded and records live responses with secrets redacted.

  @wip @REF-112
  Scenario: Replay a fixture
    Given a recorded fixture for "GET https://example.org/api" answering 200 with the body "recorded-body"
    And a test plugin whose "search" runs:
      """
      const response = await host.fetch('https://example.org/api');
      host.log.info('fetched status=' + response.status + ' body=' + (await response.text()));
      """
    When the harness calls "search"
    Then the plugin receives status 200 and body "recorded-body"
    And no network connection was attempted

  @wip @REF-112
  Scenario: Unmatched request fails the test
    Given a test plugin whose "search" runs:
      """
      await host.fetch('https://example.org/missing');
      """
    When the harness calls "search"
    Then the test fails naming the request "GET https://example.org/missing"
    And no network connection was attempted

  @wip @REF-112
  Scenario: Recording redacts secrets
    Given a test plugin whose "search" runs:
      """
      await host.fetch('https://example.org/login');
      """
    And a live endpoint answering with a "Set-Cookie" header and an "access_token" field
    When the author records fixtures with "golpo-plugin test --record"
    Then the saved fixture contains redaction markers instead of "session-cookie-value" and "secret-access-token"
