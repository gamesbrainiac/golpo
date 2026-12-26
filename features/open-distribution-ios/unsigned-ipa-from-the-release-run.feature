@open-distribution-ios @tooling
Feature: Unsigned IPA from the release run
  Mirrors the requirement "Unsigned IPA from the release run" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: IPA is produced
    When the release run builds iOS
    Then it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile

  @wip @OPN-312
  Scenario: Wrong bundle id
    When the IPA's bundle id does not end in `.open`
    Then the release check fails
