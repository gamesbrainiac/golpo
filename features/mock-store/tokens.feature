@mock-store @tooling
Feature: Token lifetime, refresh and revocation
  Access tokens expire, refresh tokens rotate with reuse detection, and protected
  endpoints answer 401 invalid_token.

  @wip @REF-407
  Scenario: Refresh rotates
    Given the mock store is running with its seed data
    And the seeded account "reader" is signed in
    When a client refreshes with a valid refresh token
    Then it receives a new access token and a new refresh token and the old refresh token stops working

  @wip @REF-407
  Scenario: Refresh token reuse
    Given the mock store is running with its seed data
    And the seeded account "reader" is signed in
    And the client has refreshed once
    When a rotated refresh token is presented again
    Then the store answers "invalid_grant" and revokes all tokens in that family

  @wip @REF-412
  Scenario: Expired access token
    Given the mock store is running with its seed data
    And the test enables the "expired-token" fault for account "reader"
    And the seeded account "reader" is signed in
    When a client calls a protected endpoint with an expired access token
    Then the store answers 401 with "invalid_token"
