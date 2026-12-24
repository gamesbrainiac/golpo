@build-flavours @tooling
Feature: Side-by-side installation on a device
  Both flavours appear on the home screen of one device with different names.

  @owner-run @wip @OPN-114
  Scenario: Both installed on one device
    Given the store build and the open build are installed on one device
    When the owner looks at the home screen
    Then both appear with the names "Golpo" and "Golpo Open"
    And neither replaced the other
