@audio-output @widget
Feature: Permissions on first use
  Nearby devices access (Android) is asked for only when the picker first opens or Cast
  is chosen, after an explanation, and the picker keeps working when denied. iOS never
  asks for local network access.

  @wip @PLY-713
  Scenario: No prompt at launch
    Given a fresh install
    When the app is used for local playback only
    Then no local network or nearby devices prompt appears

  @wip @PLY-713
  Scenario: Explanation first
    Given the permission was never requested
    When the user first opens the picker
    Then an explanation is shown before the system prompt

  @wip @PLY-713
  Scenario: Permission denied
    Given the user denied the permission
    When the picker opens
    Then phone, wired and Bluetooth outputs work and a row explains how to allow Cast devices in settings
