@audio-output @domain
Feature: Ending a remote session
  Playback returns to the phone, paused at the same position, when the remote session
  ends or another output is picked.

  @wip @PLY-709
  Scenario: Disconnect from Cast
    Given a book plays on "Kitchen" at 45:10
    When the user chooses "This phone" in the picker
    Then the receiver stops and the phone is current, paused at about 45:10

  @wip @PLY-709
  Scenario: Receiver stopped elsewhere
    Given another app takes over "Kitchen"
    When the session ends
    Then Golpo shows the phone as the output, paused at the last position
