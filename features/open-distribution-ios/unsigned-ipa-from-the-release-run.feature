@open-distribution-ios @tooling
Feature: Unsigned IPA from the release run
  Mirrors the requirement "Unsigned IPA from the release run" of the open-distribution-ios spec.

  Scenario: IPA is produced
    When the release run builds iOS
    Then it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile

  Scenario: Wrong bundle id
    When the IPA's bundle id does not end in `.open`
    Then the release check fails
