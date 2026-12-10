@plugin-host-api @domain
Feature: Host-mediated sign-in flow
  host.auth.openSignIn opens a host-owned sign-in sheet on one of the plugin's
  declared sign-in domains and returns only the callback address and the named
  cookies.

  @wip @PLG-414
  Scenario: Successful sign-in returns only the callback
    Given an account plugin with the sign-in domain "accounts.example.org"
    When the user completes sign-in and the page redirects to the callback address with "?code=abc"
    Then the promise resolves with that callback address
    And the plugin never receives the typed username or password

  @wip @PLG-423
  Scenario: Sign-in URL outside the sign-in domains
    Given an account plugin with the sign-in domain "accounts.example.org" and the network domain "api.example.org"
    When the plugin opens a sign-in on the address "https://api.example.org/login"
    Then the call rejects with plugin-fault reason "sign-in-domain-not-allowed"
    And no sheet opens

  @wip @PLG-414
  Scenario: Any account plugin may capture named cookies
    Given an account plugin with the sign-in domain "accounts.example.org"
    And the plugin asks to capture the cookie "session"
    When sign-in completes on its sign-in domain
    Then the result carries only the "session" cookie of that domain

  @wip @PLG-414
  Scenario: User cancels sign-in
    Given an account plugin with the sign-in domain "accounts.example.org"
    And the plugin has opened its sign-in sheet
    When the user closes the sign-in sheet
    Then the promise rejects with auth-required reason "cancelled"
