@build-flavours @domain
Feature: Nothing remote can flip the flavour
  The flavour is one compile-time constant. No setting, remote configuration or
  plugin can change it at run time.

  @wip @OPN-114
  Scenario: Nothing remote can flip the flavour
    Given the store flavour is running
    When remote content or a plugin response asks to enable open-only features
    Then the request is ignored
    And the open-only features remain absent
