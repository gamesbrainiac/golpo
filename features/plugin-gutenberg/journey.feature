@plugin-gutenberg @tooling
Feature: Gutenberg journey
  The end-to-end journey searches the frozen catalogue, downloads a stand-in
  copy of the chosen file (the novel's 27 chapters and headings with made-up
  text) from a server inside the test, links it, matches chapters and opens the
  text. The host runs it here; `make e2e-android` runs the same file on a tablet.

  Scenario: Gutenberg journey
    When the end-to-end job searches "dracula", links the EPUB to the Dracula audiobook and opens the Text tab
    Then the text is linked, 27 of 27 chapters are matched and the Text tab shows chapter 1
