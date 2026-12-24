@build-flavours @tooling
Feature: Distinguishable app icon on a device
  The open icon carries a badge that does not rely on colour alone.

  @owner-run @wip @OPN-114
  Scenario: Two icons on one screen
    Given both apps are on the home screen
    When the owner compares the two icons
    Then the open icon carries a visible shape or text badge that the store icon lacks
