# Generated copy of features/chapter-matching/correction-points-are-durable-and-clearable-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Correction points are durable and clearable
  Corrections are cleared for a chapter or the whole book after a confirmation.

  @wip
  Scenario: Clear corrections
    When the user chooses "Clear corrections" for this book and confirms
    Then all its points are removed and the estimate falls back to pure proportion
