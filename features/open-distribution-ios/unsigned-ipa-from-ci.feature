@open-distribution-ios @tooling
Feature: Unsigned IPA from CI
  Mirrors the requirement "Unsigned IPA from CI" of the open-distribution-ios spec.

  @wip @OPN-312
  Scenario: IPA is produced
    When the release pipeline builds iOS
    Then it produces `golpo-open-<version>.ipa` that contains no signing identity or provisioning profile

  @wip @OPN-312
  Scenario: Wrong bundle id
    When the IPA's bundle id does not end in `.open`
    Then the release check fails
