# Generated copy of features/follow-the-audio/speech-data-is-asked-for-once.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: Speech data is asked for once
  Mirrors the requirement "Speech data is asked for once" of the follow-the-audio spec.

  @wip
  Scenario: The question names the size and the source
    When the listener turns on "Follow the audio" and the speech data is not on the device
    Then Golpo names its size and its source and downloads nothing before the listener agrees

  @wip
  Scenario: Changed speech data is not used
    When the downloaded speech data is not the expected file
    Then it is deleted unopened and the listener can try again

  @wip
  Scenario: A language without speech data
    When the text of a book is in a language Golpo has no speech data for
    Then Golpo says so in place of the offer and the estimate stays
