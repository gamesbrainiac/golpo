@plugin-mock-store @tooling
Feature: Account summary
  getAccount returns the signed-in flag, display name, credit balance and
  owned count from the store, and answers signed out without a request when
  no tokens are stored.

  @wip @REF-506
  Scenario: Signed-in summary
    Given the mock store plugin is loaded on the harness
    When the seeded user with 3 credits and 2 owned titles is signed in
    Then getAccount returns that name, creditBalance: 3 and ownedCount: 2

  @wip @REF-506
  Scenario: Signed out
    Given the mock store plugin is loaded on the harness
    When no tokens are stored
    Then getAccount resolves { signedIn: false } and sends no request
