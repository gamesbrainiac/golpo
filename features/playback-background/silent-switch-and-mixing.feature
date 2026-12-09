@playback-background @domain
Feature: Silent switch and mixing
  Audiobook audio is heard regardless of the iOS silent switch, and other apps' audio
  stops when playback starts unless the user chose to mix.

  @owner-run
  Scenario: Silent switch on
    Given the iOS ring/silent switch is on silent
    When the user plays a book
    Then audio is heard

  @wip @PLY-204
  Scenario: Mix with others
    Given mixing with other audio is enabled and music is playing
    When the user plays a book
    Then both play and the book is not paused by the music app
