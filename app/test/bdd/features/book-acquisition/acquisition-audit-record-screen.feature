# Generated copy of features/book-acquisition/acquisition-audit-record-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Acquisition audit record screen
  The history is read out one sentence per record.

  @wip
  Scenario: History is readable by assistive tech
    Given a screen reader is on
    And the acquisition history of "Mock Store" holds a completed credit acquisition of "Dracula" on 5 March
    When a screen reader focuses the history record of "Dracula"
    Then it reads "5 March, Dracula, 1 credit, completed"
