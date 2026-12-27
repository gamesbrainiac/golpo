@audio-output @domain
Feature: Remote volume and reconnection
  The volume buttons change the remote device's volume while a remote output is current,
  and Golpo reconnects to the same device after a network drop.

  Scenario: Volume buttons
    Given a book plays on "Kitchen"
    When the user presses the phone volume up button
    Then the volume of "Kitchen" rises and the phone's media volume does not change

  Scenario: Network drop
    Given a book plays on "Kitchen"
    When Wi-Fi drops for 10 seconds and returns
    Then Golpo shows "Reconnecting" and then resumes control of the same session

  Scenario: Reconnect fails
    Given Golpo cannot reach "Kitchen" for 30 seconds
    When the time passes
    Then playback ends on the phone, paused at the last position, with an explanation
