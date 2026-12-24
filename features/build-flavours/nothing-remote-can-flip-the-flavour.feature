@build-flavours @domain
Feature: Nothing remote can flip the flavour
  No setting, remote configuration or plugin can change the flavour or the
  store-safe flag at run time.

  @wip @OPN-114
  Scenario: Nothing remote can flip the flavour
    Given the store flavour is running
    When remote content or a plugin response asks to enable open-only features
    Then the request is ignored
    And the open-only features remain absent
