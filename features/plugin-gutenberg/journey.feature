@plugin-gutenberg @tooling
Feature: Gutenberg journey
  The end-to-end journey searches the frozen catalogue, downloads a recorded
  copy of the chosen file, links it, matches chapters and opens the text.

  @wip @TXT-502
  Scenario: Gutenberg journey
    When the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab
    Then the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1
