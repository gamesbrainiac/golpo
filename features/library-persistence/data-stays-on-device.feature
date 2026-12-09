@library-persistence @domain
Feature: Data stays on device
  Library data stays local. The platform backup exclusion is in
  platform-backup-exclusion.feature and the control accessibility in
  backup-controls.feature.

  @wip @LIB-112
  Scenario: No network use
    When the library is saved, loaded, exported or restored
    Then no network request is made
