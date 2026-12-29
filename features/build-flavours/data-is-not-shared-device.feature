@build-flavours @tooling
Feature: Data is not shared between flavours on a device
  A second flavour starts empty.

  @owner-run
  Scenario: Opening the second flavour
    Given a device that has the store build with a library
    When the owner installs and opens the open build
    Then the open build starts with an empty library and empty settings
