@open-distribution-ios @tooling
Feature: iOS install instructions
  Mirrors the requirement "iOS install instructions" of the open-distribution-ios spec.

  Scenario: SideStore note
    When the guide is searched for SideStore
    Then it says the same source may work but is not tested or supported
