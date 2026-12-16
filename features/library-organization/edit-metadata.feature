@library-organization @domain
Feature: Rename and edit metadata and cover
  Editing a book changes the library entry and never the audio files.

  Scenario: Rename
    Given the library holds the book "Dune" with an audio file
    When the user changes the title of "Dune" to "Dune (1965)"
    Then the library lists the book "Dune (1965)"
    And searching "1965" lists the book "Dune (1965)"
    And the audio file of the book is untouched

  Scenario: Replace the cover
    Given the library holds the book "Dune" with an audio file
    When the user picks an image of 4000 by 4000 pixels as the cover of "Dune"
    Then the book "Dune" uses that image as its cover
    And the stored cover is scaled down to a bounded size

  Scenario: Remove custom cover
    Given the library holds the book "Dune" with a custom cover and an embedded cover
    When the user removes the custom cover of "Dune"
    Then the book "Dune" shows its embedded cover
