@locate-by-listening @widget
Feature: Only the book's own audio, only on the device
  The seconds before the position, from the book's own file, and no server.

  @wip @LOC-602
  Scenario: No recognition on the device means none
    Given the system could recognise the language only through a server
    When the listener asks for "Find my place"
    Then nothing is recognised and the listener reads that the device cannot do it
