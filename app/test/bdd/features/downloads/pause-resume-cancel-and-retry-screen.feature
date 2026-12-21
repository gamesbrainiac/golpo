# Generated copy of features/downloads/pause-resume-cancel-and-retry-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Pause, resume, cancel and retry screen
  The controls of an entry are labelled and large enough.

  @wip
  Scenario: Controls are accessible
    Given a screen reader is on
    And the Downloads tab shows "Dracula" downloading
    When a screen reader focuses the controls of "Dracula"
    Then each control has a label naming action and title, for example "Pause Dracula"
    And each control has a target of at least 44 points
