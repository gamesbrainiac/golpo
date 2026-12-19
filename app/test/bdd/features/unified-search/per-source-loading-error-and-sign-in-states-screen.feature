# Generated copy of features/unified-search/per-source-loading-error-and-sign-in-states-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Per-source sign-in state screen
  A source that needs an account offers sign-in from its own section.

  @wip
  Scenario: Auth required offers sign-in
    Given the Search tab shows "Mock Store" rejected with "auth-required"
    Then the section of "Mock Store" shows "Sign in to search Mock Store"
    When the user taps "Sign in to search Mock Store"
    Then the sign-in flow of "Mock Store" opens
