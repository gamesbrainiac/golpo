# Generated copy of features/chapter-matching/correction-points-im-hearing-this-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Correction points ("I'm hearing this")
  Paragraph actions open on a tap.

  @wip
  Scenario: Paragraph actions need no long-press
    When the user taps a paragraph
    Then the paragraph actions open without a long-press and text selection and link taps still work
