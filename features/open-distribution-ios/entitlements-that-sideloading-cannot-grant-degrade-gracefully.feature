@open-distribution-ios @tooling
Feature: Entitlements that sideloading cannot grant degrade gracefully
  Mirrors the requirement "Entitlements that sideloading cannot grant degrade gracefully" of the open-distribution-ios spec.

  Scenario: Feature list is published
    When the install guide is read
    Then it lists each feature unavailable or reduced when sideloaded and why

  Scenario: No remote push dependency
    When the open IPA's entitlements are inspected
    Then none is required for core features and none depends on remote push
