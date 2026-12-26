@build-flavours @tooling
Feature: Side-by-side installation
  The flavours differ in application id or bundle id (the suffix .open) and in
  launcher name, so both can be installed on one device.

  @wip @OPN-114
  Scenario: Identifier check on built packages
    Given a built open package and a built store package
    When the build check inspects the application or bundle id of each
    Then the open id ends in ".open"
    And the store id does not
