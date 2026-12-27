@audio-output @domain
Feature: Serving local files to Cast
  Local files are served to a Cast receiver only over the local network, behind a
  per-session unguessable URL, one file at a time, and serving stops when the
  session ends.

  Scenario: Unguessable URL
    Given a local book is cast
    When a request uses a path without the session token
    Then the server returns a not-found response

  Scenario: Session ends
    Given a book was cast and the session ended
    When the old URL is requested
    Then the request is refused and no listener remains

  Scenario: Only the file being played
    Given a book of two files is cast and its first file plays on "Kitchen"
    When the book moves on to the second file
    Then only the second file can be fetched and the address of the first no longer works

  Scenario: Phone leaves Wi-Fi
    Given a local book plays on "Kitchen"
    When the phone leaves the Wi-Fi network
    Then playback pauses with the message "Phone is no longer on the same network" and resumes on rejoining

  Scenario: Unsupported format
    Given a file format the receiver cannot play
    When the user picks that receiver
    Then it is not started, the book stays on the phone and the message names the format
