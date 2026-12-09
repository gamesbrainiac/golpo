# Generated copy of features/player-ui/accessibility-labels.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Accessibility labels and targets
  Every control has a label, a role and a target of at least 44 by 44 points, and announces state changes.

  @wip
  Scenario: Labels on the main controls
    Given a screen reader is on
    When focus moves over the transport controls
    Then each is read with its action and interval

  @wip
  Scenario: Target size
    When the layout is measured
    Then every interactive control is at least 44 by 44 points

  @wip
  Scenario: Play state is announced
    Given a screen reader is on
    When the user activates play
    Then the control label changes to "Pause"
