@plugin-mock-store @tooling
Feature: Sign-out wipes secrets
  signOut revokes the refresh token at the store when it is reachable, removes
  every token from secure storage and resolves even when the store cannot be
  reached.

  @wip @REF-511
  Scenario: Sign out online
    Given the mock store plugin is loaded on the harness
    When the user signs out
    Then the store receives a revoke request and secure storage holds no tokens afterwards

  @wip @REF-511
  Scenario: Sign out offline
    Given the mock store plugin is loaded on the harness
    When the device is offline
    Then local tokens are still removed and signOut resolves

  @wip @REF-511
  Scenario: Revoked tokens are unusable
    Given the mock store plugin is loaded on the harness
    When a revoked refresh token is presented to the store after sign-out
    Then the store answers invalid_grant
