@build-flavours @tooling
Feature: Store flavour never references open channels
  The store artefact holds neither the releases repository address nor the
  AltStore source address, and the store build never contacts them.

  @wip @OPN-114
  Scenario: No channel strings in the store artefact
    Given a store artefact
    When it is scanned for the releases repository address and the AltStore source address
    Then neither address is present

  @wip @OPN-114
  Scenario: No requests from the store build
    Given the store build runs its full journey tests
    When the recorded outbound requests are read
    Then no request went to the releases repository
