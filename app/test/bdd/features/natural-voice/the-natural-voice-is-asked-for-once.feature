# Generated copy of features/natural-voice/the-natural-voice-is-asked-for-once.feature - do not edit; run tools/bdd/sync-features.sh
@natural-voice @widget
Feature: The natural voice is asked for once
  Mirrors the requirement "The natural voice is asked for once" of the natural-voice spec.

  @wip
  Scenario: The first reading asks
    When the listener taps "Read aloud" for the first time and the natural voice is not on the device
    Then Golpo names the size and the source of the natural voice and downloads nothing before the listener agrees

  @wip
  Scenario: Reading does not wait for the download
    When the listener agreed to the download and it is not finished
    Then the voice of the device reads the summary at once

  @wip
  Scenario: A no is remembered
    When the listener answered with "Use this device's voice"
    Then the next summary is read with the voice of the device without a question
