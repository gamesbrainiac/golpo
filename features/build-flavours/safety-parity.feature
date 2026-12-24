@build-flavours @domain
Feature: Safety behaviour is identical in both flavours
  The sandbox, consent model, unverified-plugin warning and spend confirmation
  do not differ between the store and open flavours.

  @wip @OPN-114
  Scenario: Unverified warning in the open edition
    Given the open flavour is running
    When an unsigned plugin is installed
    Then the full unverified warning is required
    And the risk tick is required

  @wip @OPN-114
  Scenario: Spending confirmation in both flavours
    Given the flavour under test
    When a plugin requests a credit spend
    Then the host-owned confirmation sheet is shown
    And no setting skips the confirmation

  @wip @OPN-114
  Scenario: Parity test
    Given the safety scenarios run against the store flavour and the open flavour
    When the observable results are compared
    Then each safety scenario produces the same result in both flavours
