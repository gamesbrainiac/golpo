@build-flavours @tooling
Feature: Flavour and store-safe flag agree
  The flavour and the store-safe flag are compile-time constants that must agree:
  the store flavour implies safe mode on and the open flavour implies it off.

  @wip @OPN-114
  Scenario: Flag and flavour agree
    When a build sets the "store" flavour with store-safe mode "off"
    Then the build fails with an error naming the inconsistency
