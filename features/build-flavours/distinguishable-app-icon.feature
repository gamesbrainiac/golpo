@build-flavours @tooling
Feature: Distinguishable app icon
  The open icon set must hold every required density, and the build check names
  any size that is missing.

  @wip @OPN-114
  Scenario: Missing icon variant fails the build
    Given the open icon set lacks the density "xxhdpi"
    When the icon check runs
    Then the check fails and names the missing size "xxhdpi"
