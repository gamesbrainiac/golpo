# Generated copy of features/build-flavours/sign-in-callback-follows-the-flavour.feature - do not edit; run tools/bdd/sync-features.sh
@build-flavours @widget
Feature: Sign-in callback follows the flavour
  The app gives the plugin host the callback scheme of its own flavour, and the
  Android build of that flavour registers the same scheme and no other.

  @wip
  Scenario: Sign-in callback follows the flavour
    Given the store flavour is running
    And a plugin with sign-in is installed
    When the plugin reads its sign-in callback address
    Then the address uses the scheme "golpo-plugin"
    And "golpo-plugin" is the only plugin scheme the store build registers with the system
