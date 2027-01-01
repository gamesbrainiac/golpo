# Generated copy of features/follow-the-audio/maps-belong-to-their-book.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: Maps belong to their book
  Mirrors the requirement "Maps belong to their book" of the follow-the-audio spec.

  @wip
  Scenario: Another text is linked
    When the listener links another text to a book that has a map
    Then the old map is gone and the estimate uses the listener's own points again

  @wip
  Scenario: A backup holds no heard words
    When the listener exports the library while a map is half done
    Then the backup holds neither the map nor words that were heard
