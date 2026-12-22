# Generated copy of features/chapter-matching/audiobooks-without-chapter-metadata-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Audiobooks without chapter metadata
  Files act as chapters; a one-file audiobook estimates only on opt-in.

  @wip
  Scenario: Single file, no chapters
    Given a one-file audiobook without chapters and a 27-chapter text
    When the text is linked
    Then the card shows the no-chapters message with the whole-book estimate switch off, and the reader shows no marker and does not auto-scroll
