@plugin-librivox @tooling @e2e
Feature: LibriVox journey
  The end-to-end journey (search, details, download descriptor, download,
  appears in library, plays) runs against the recorded fixtures served by the
  mock store's fixtures mode.

  @wip @REF-606
  Scenario: LibriVox journey
    When the end-to-end job searches "dracula", opens a result, downloads it and opens it from the library
    Then the book is listed with its chapters and playback starts, with the audio served from the fixture server
