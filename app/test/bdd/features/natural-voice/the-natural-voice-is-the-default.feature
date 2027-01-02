# Generated copy of features/natural-voice/the-natural-voice-is-the-default.feature - do not edit; run tools/bdd/sync-features.sh
@natural-voice @widget
Feature: The natural voice is the default
  Mirrors the requirement "The natural voice is the default" of the natural-voice spec.

  @wip
  Scenario: A summary is read with the natural voice
    When the natural voice is on the device and the listener taps "Read aloud" on an English summary
    Then the natural voice reads it from the first sentence to the last

  @wip
  Scenario: A summary in another language
    When the listener taps "Read aloud" on a summary that is not in English
    Then the voice of the device reads it and Golpo does not offer the natural voice

  @wip
  Scenario: The listener prefers the voice of the device
    When the listener chooses "This device's voice" in Settings
    Then every summary is read with the voice of the device and no download is offered
