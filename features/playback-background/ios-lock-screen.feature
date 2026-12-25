@playback-background @domain
Feature: iOS lock screen and Control Centre controls
  On iOS the card shows rewind, play or pause and forward and no output icon. Chapter
  commands are enabled only while a Bluetooth or wired output is current, so the card
  keeps its skip buttons on the phone speaker.

  Scenario: Card content
    Given a book is playing on iOS
    When Control Centre is opened
    Then it shows cover, title, chapter and author, a scrubber, rewind, play or pause and forward

  Scenario: No output icon on the lock screen
    Given a book plays on iOS through a Bluetooth device
    When the lock screen card is shown
    Then it has no output icon of its own

  Scenario: Chapter commands on a headset
    Given a Bluetooth headset is the current output on iOS
    When the headset next button is pressed
    Then playback moves to the next chapter

  Scenario: Skip buttons on the speaker
    Given the phone speaker is the current output on iOS
    When the lock screen card is shown
    Then it offers rewind and forward and the chapter commands are off

  Scenario: Scrub from the lock screen
    Given the lock screen card is shown
    When the user drags the scrubber to 20:00
    Then playback seeks to 20:00

  Scenario: Paused card stays
    Given the user pauses from the lock screen
    When the screen stays locked
    Then the card remains and play resumes playback
