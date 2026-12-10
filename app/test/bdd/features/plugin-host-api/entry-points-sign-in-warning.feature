# Generated copy of features/plugin-host-api/entry-points-sign-in-warning.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-host-api @widget
Feature: Unverified account plugins warn at every sign-in
  Before each sign-in sheet of an unverified plugin opens, the host shows its
  own warning; no setting skips it.

  @wip
  Scenario: Warning before sign-in
    Given an unverified account plugin "Mock Store" with the sign-in domain "accounts.example.org"
    When the plugin calls openSignIn
    Then the host shows the warning naming "Mock Store" and "accounts.example.org"
    And the sign-in page opens only after the user taps "Continue to sign in"

  @wip
  Scenario: Warning declined
    Given an unverified account plugin "Mock Store" with the sign-in domain "accounts.example.org"
    And the plugin has called openSignIn
    When the user taps "Cancel" on the warning
    Then no page is loaded
    And the call rejects with auth-required reason "cancelled"

  @wip
  Scenario: First-party plugins sign in directly
    Given a first-party account plugin "Mock Store" with the sign-in domain "accounts.example.org"
    When the plugin calls openSignIn
    Then the sign-in sheet opens without the warning
