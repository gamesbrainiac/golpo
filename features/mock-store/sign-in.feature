@mock-store @tooling
Feature: Browser sign-in with authorization code and PKCE
  An OAuth-style authorization page with seeded users, one-time codes that expire
  after 60 seconds, and only the two registered redirect addresses.

  @wip @REF-407
  Scenario: Successful sign-in
    Given the mock store is running with its seed data
    When a user signs in with valid seeded credentials and approves
    Then the browser is redirected to the callback with a code that exchanges for an access and a refresh token

  @wip @REF-406
  Scenario: Unregistered redirect address
    Given the mock store is running with its seed data
    When an authorization request names the redirect address "golpo-plugin://callback/org.example.other"
    Then the page shows an error and issues no code

  @wip @REF-406
  Scenario: Wrong password
    Given the mock store is running with its seed data
    When the user submits a wrong password
    Then the page shows an error and issues no code

  @wip @REF-407
  Scenario: Replayed or wrong-verifier code
    Given the mock store is running with its seed data
    When a code is exchanged twice or with a wrong PKCE verifier
    Then the token endpoint answers "invalid_grant"

  @wip @REF-406
  Scenario: Sign-in page is accessible
    Given the mock store is running with its seed data
    When a screen reader user opens the authorization page
    Then fields have labels, the submit button is at least 44 pt, and text scales to 200% without clipping
