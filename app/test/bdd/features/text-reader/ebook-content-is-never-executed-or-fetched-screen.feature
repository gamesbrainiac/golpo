# Generated copy of features/text-reader/ebook-content-is-never-executed-or-fetched-screen.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Ebook content in the reader is never executed or fetched
  External links need a confirmation and the reader makes no network request.

  @security
  Scenario: External link
    Given the Text tab is open on a chapter with a link to "https://example.org/page"
    When the user taps the link
    Then a confirmation shows the full address "https://example.org/page"
    And the page opens in the system browser only after the user confirms

  @security
  Scenario: Offline reading makes no requests
    Given network monitoring is on
    When a book is read in the Text tab
    Then the reader makes no network request
