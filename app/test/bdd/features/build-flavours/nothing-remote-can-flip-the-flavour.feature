# Generated copy of features/build-flavours/nothing-remote-can-flip-the-flavour.feature - do not edit; run tools/bdd/sync-features.sh
@build-flavours @widget
Feature: Nothing remote can flip the flavour
  The flavour is one compile-time constant. No setting, remote configuration or
  plugin can change it at run time.

  Scenario: Nothing remote can flip the flavour
    Given the store flavour is running
    When remote content or a plugin response asks to enable open-only features
    Then the request is ignored
    And the open-only features remain absent
