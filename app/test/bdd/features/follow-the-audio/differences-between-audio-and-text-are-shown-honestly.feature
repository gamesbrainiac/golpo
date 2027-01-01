# Generated copy of features/follow-the-audio/differences-between-audio-and-text-are-shown-honestly.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: Differences between audio and text are shown honestly
  Mirrors the requirement "Differences between audio and text are shown honestly" of the follow-the-audio spec.

  @wip
  Scenario: The narrator reads something the text does not have
    When the audio reaches a passage that is not in the text
    Then no sentence is marked, a quiet line says that this part is not in the text, and following goes on after it
