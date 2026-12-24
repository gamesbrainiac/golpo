@build-flavours @tooling
Feature: Data is not shared between flavours
  Each flavour keeps its own library, settings, plugins, secrets and downloads.

  @wip @OPN-114
  Scenario: No cross-reads
    Given the manifests of both flavours
    When they are inspected for shared user ids, queries and app groups
    Then neither requests access to the storage or secure storage of the other
