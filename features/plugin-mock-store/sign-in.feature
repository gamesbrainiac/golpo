@plugin-mock-store @tooling
Feature: Sign in through the host
  signIn starts the store's authorization code flow with a fresh PKCE verifier
  and host.auth.callbackUrl as the redirect address, exchanges the code for
  tokens and keeps them only in secure storage. The plugin never sees the
  username or password.

  @wip @REF-504
  Scenario: Successful sign-in
    Given the mock store plugin is loaded on the harness
    When the user completes the store's sign-in page
    Then the plugin stores access and refresh tokens in secure storage and getAccount reports signedIn: true

  @wip @REF-504
  Scenario: User cancels
    Given the mock store plugin is loaded on the harness
    When the user closes the sign-in sheet
    Then signIn rejects with "auth-required" reason "cancelled" and nothing is stored

  @wip @REF-504
  Scenario: Unverified warning before the store page
    Given the mock store plugin is loaded on the harness
    When the installed, unverified plugin starts a sign-in
    Then the host's warning naming "mock-store.golpo.test" is shown before the store's sign-in page loads

  @wip @REF-504
  Scenario: Code exchange rejected
    Given the mock store plugin is loaded on the harness
    When the token endpoint answers invalid_grant
    Then signIn rejects with "auth-required" reason "exchange-failed" and nothing is stored
