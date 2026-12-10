@plugin-mock-store @tooling
Feature: Token refresh
  The plugin refreshes the access token transparently when it is expired or
  answered with invalid_token, with one refresh at a time, stores the rotated
  refresh token before using the new access token and retries once.

  @wip @REF-505
  Scenario: Expired access token refreshed
    Given the mock store plugin is loaded on the harness
    When getAccount is called after the access token expired
    Then the plugin refreshes, stores the new tokens and returns the account without the host seeing an error

  @wip @REF-505
  Scenario: Refresh token revoked
    Given the mock store plugin is loaded on the harness
    When the refresh answers invalid_grant
    Then the plugin clears its tokens and rejects with "auth-required" and the host shows "Sign in again"

  @wip @REF-505
  Scenario: Concurrent calls refresh once
    Given the mock store plugin is loaded on the harness
    When two entry-point calls find the token expired at the same time
    Then only one refresh request is sent and both calls succeed
