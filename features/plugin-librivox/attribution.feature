@plugin-librivox @tooling
Feature: Public-domain attribution
  Details say the recording is in the public domain and read by volunteers,
  name the readers and link to the LibriVox page.

  @wip @REF-206
  Scenario: Attribution shown
    Given the LibriVox plugin is loaded on the harness
    When details are returned for a recording
    Then the description ends with a line naming the readers, the public-domain notice and the LibriVox page link
