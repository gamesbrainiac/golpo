# Generated copy of features/settings-overview/nothing-typed-is-lost-without-a-word.feature - do not edit; run tools/bdd/sync-features.sh
@settings-overview @widget
Feature: Nothing typed is lost without a word
  Mirrors the requirement "Nothing typed is lost without a word" of the settings-overview spec.

  Scenario: Going back asks first
    When the listener has typed an address on the AI summaries page and goes back
    Then Golpo asks before it drops what was typed, and "Keep editing" leaves the page as it was

  Scenario: Leaving without saving drops it
    When the listener has typed an address on the AI summaries page, goes back and chooses to leave without saving
    Then the overview is open and the page no longer has what was typed

  Scenario: Another row asks first
    When the listener has typed a token on the AI summaries page beside the list and taps the Plugins row
    Then Golpo asks, and the Plugins page opens only after the listener chose to leave

  Scenario: Another tab asks first
    When the listener has typed a token on the AI summaries page and taps another tab of the app
    Then Golpo asks, and the tab opens only after the listener chose to leave

  Scenario: A link asks first
    When the listener has typed a token on the AI summaries page and a notification opens the Downloads tab
    Then Golpo asks, and the tab opens only after the listener chose to leave

  Scenario: Adding another source asks first
    When the listener has typed another address for the only AI source and taps "Add another source"
    Then Golpo asks, and the page for a new source opens only after the listener chose to leave

  Scenario: Nothing to lose, no question
    When the listener types the address that is already saved and goes back
    Then the overview is open without a question

  Scenario: Turning the device neither asks nor loses anything
    When the listener has typed an address and a token and turns the device
    Then no question is shown and both are still there

  Scenario: The question does not show what was typed
    When Golpo asks about a typed address and token
    Then the question names neither of them, also for a screen reader
