@library-organization @domain
Feature: Delete books and folders
  Deleting a book whose audio Golpo copied removes its data and its audio files
  from the device. Linked books are in delete-linked.feature.

  Scenario: Delete a copied book and its files
    Given the library holds the book "Dune" with progress, a bookmark and an audio file
    When the user deletes the book "Dune" and confirms
    Then the book "Dune" is no longer in the library
    And its progress and bookmark are removed
    And its audio file is removed from the device

  Scenario: Delete the book that is playing
    Given the library holds the book "Dune" with an audio file
    And the book "Dune" is loaded in the player
    When the user deletes the book "Dune" and confirms
    Then playback stops and the player unloads the book before its audio file is removed

  Scenario: Delete failure
    Given the library holds the book "Dune" with an audio file that cannot be removed
    When the user deletes the book "Dune" and confirms
    Then the book "Dune" is still in the library
    And an error naming "Dune" is reported
