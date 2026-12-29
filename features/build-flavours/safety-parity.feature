@build-flavours @tooling
Feature: Safety behaviour is identical in both flavours
  The sandbox, host API, every install route with its consent screen and
  unverified warning, and spend confirmation do not differ between the store
  and open flavours. The flavour is fixed at
  compile time, so the steps run the safety test set twice, with the store
  defines and with the open defines (make flavour-parity), and compare.
  The double run is not part of make check (owner decision). It runs by hand
  before every push, as a line of make build-check, so make bdd lists these
  scenarios and does not run them.

  @owner-run
  Scenario: Unverified warning in the open edition
    Given the open flavour is running
    When an unsigned plugin is installed
    Then the full unverified warning is required
    And the risk tick is required

  @owner-run
  Scenario: Unverified warning in both editions
    Given the flavour under test
    When an unsigned plugin is installed
    Then the full unverified warning is required
    And the risk tick is required

  @owner-run
  Scenario: Spending confirmation in both flavours
    Given the flavour under test
    When a plugin requests a credit spend
    Then the host-owned confirmation sheet is shown
    And no setting skips the confirmation

  @owner-run
  Scenario: Parity test
    Given the safety scenarios run against the store flavour and the open flavour
    When the observable results are compared
    Then each safety scenario produces the same result in both flavours
    And installs from a file, a link, a repository and a manifest are among them
