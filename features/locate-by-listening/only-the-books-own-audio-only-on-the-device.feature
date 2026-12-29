@locate-by-listening @domain
Feature: Only the book's own audio, only on the device
  The seconds before the position, from the book's own file, and no server.

  Scenario: Window before the position
    Given a book paused at 12:00 of a chapter
    When Golpo listens
    Then the audio given to the system is 11:45 to 12:00 of that book's file

  Scenario: Works offline
    Given the device is offline and the language data is installed
    When the listener pauses with the Text tab showing
    Then the place is found as when online

  Scenario: Words are not kept
    When a recognition ends, with or without a result
    Then neither the audio window nor the recognised words are in the database, the logs, a backup or a file

  Scenario: Audio is not on the device
    Given the part of the book before the position is not downloaded or its file is missing
    When Golpo would listen
    Then no recognition starts, and the last attempts say that this part is not on the device
