@library-persistence @widget
Feature: Audio excluded from platform backup
  Automatic cloud backup of the app leaves out the audio.

  @wip @LIB-119
  Scenario: Audio excluded from platform backup
    When the platform makes an automatic cloud backup of the app
    Then the audio and cover storage directories are excluded from it
