@audio-output @domain
Feature: Serving local files to Cast
  Local files are served to a Cast receiver only over the local network, behind a
  per-session unguessable URL, and serving stops when the session ends.

  @wip @PLY-710
  Scenario: Unguessable URL
    Given a local book is cast
    When a request uses a path without the session token
    Then the server returns a not-found response

  @wip @PLY-710
  Scenario: Session ends
    Given a book was cast and the session ended
    When the old URL is requested
    Then the request is refused and no listener remains

  @wip @PLY-711
  Scenario: Phone leaves Wi-Fi
    Given a local book plays on "Kitchen"
    When the phone leaves the Wi-Fi network
    Then playback pauses with the message "Phone is no longer on the same network" and resumes on rejoining

  @wip @PLY-711
  Scenario: Unsupported format
    Given a file format the receiver cannot play
    When the user picks that receiver
    Then it is not started, the book stays on the phone and the message names the format
