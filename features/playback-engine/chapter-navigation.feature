@playback-engine @domain
Feature: Chapter navigation
  Chapters are exposed with previous, next and jump navigation. Previous
  chapter restarts the current chapter when more than 3 seconds into it,
  otherwise it goes to the preceding chapter.

  @wip @PLY-106
  Scenario: Next chapter
    Given playback is in chapter 2 of 10
    When the user taps next chapter
    Then playback starts at the beginning of chapter 3

  @wip @PLY-106
  Scenario: Previous chapter restarts first
    Given playback is 20 seconds into chapter 4
    When the user taps previous chapter
    Then playback restarts at the beginning of chapter 4

  @wip @PLY-106
  Scenario: Previous chapter within 3 seconds
    Given playback is 2 seconds into chapter 4
    When the user taps previous chapter
    Then playback starts at the beginning of chapter 3

  @wip @PLY-106
  Scenario: Book without chapters
    Given a book with no chapter metadata
    When the book is opened
    Then each file is treated as a chapter named after the file, or the whole book is one chapter when it has a single file
