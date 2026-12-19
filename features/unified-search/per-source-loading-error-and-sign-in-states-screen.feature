@unified-search @widget
Feature: Per-source sign-in state screen
  A source that needs an account offers sign-in from its own section.

  @wip @SRD-112
  Scenario: Auth required offers sign-in
    Given the Search tab shows "Mock Store" rejected with "auth-required"
    Then the section of "Mock Store" shows "Sign in to search Mock Store"
    When the user taps "Sign in to search Mock Store"
    Then the sign-in flow of "Mock Store" opens
