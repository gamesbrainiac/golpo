# Generated copy of features/library-organization/reset-progress.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Reset progress with confirmation
  Resetting progress asks for confirmation first.

  @wip
  Scenario: Reset progress with confirmation
    Given the library has the book "Dune" at 42% progress
    When the user chooses reset progress for "Dune" and confirms
    Then the row of "Dune" shows the text "0%"
    And the row of "Dune" shows the text "Not started"

  @wip
  Scenario: Cancel reset
    Given the library has the book "Dune" at 42% progress
    When the user chooses reset progress for "Dune" and cancels the confirmation
    Then the row of "Dune" shows the text "42%"
