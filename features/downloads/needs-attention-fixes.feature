@downloads @widget
Feature: Needs attention fixes
  Each failure maps to a plain reason and one fix action.

  @wip @SRD-320
  Scenario: Sign in fixes an entry
    Given the Downloads tab shows "Dracula" needing sign-in
    When the user taps "Sign in" and completes sign-in
    Then the entry resumes automatically from its saved offset

  @wip @SRD-320
  Scenario: Plugin message is plain text
    Given a plugin error message that contains markup
    When the Downloads tab is displayed
    Then the message is displayed literally
    And the message is truncated to 200 characters and attributed to the plugin

  @wip @SRD-320
  Scenario: Several failures
    Given 3 entries need attention for the same plugin sign-in
    When the user completes one sign-in
    Then all 3 entries resume

  @wip @SRD-323
  Scenario: Fix actions are accessible
    Given a screen reader is on
    And the Downloads tab shows "Dracula" needing sign-in
    When a screen reader focuses the fix action
    Then it reads "Sign in to continue Dracula"
    And the fix action has a target of at least 44 points
