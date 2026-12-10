@plugin-host-api @domain
Feature: Download descriptor contract
  getDownload(id) returns a descriptor whose file URLs are HTTPS and on the
  plugin's allowlist; the host does all downloading.

  @wip @PLG-414
  Scenario: DRM-free multi-file descriptor
    Given a plugin allowed to fetch from "archive.org"
    And the plugin returns a descriptor of 12 MP3 files with sizes and chapter titles
    When the host requests the download of "B001"
    Then the host accepts the descriptor for hand-off to the download manager

  @wip @PLG-414
  Scenario: File URL outside the allowlist
    Given a plugin allowed to fetch from "archive.org"
    And the plugin returns a descriptor with a file on the domain "evil.example"
    When the host requests the download of "B001"
    Then the host rejects the whole descriptor with plugin-fault reason "invalid-descriptor"

  @wip @PLG-414
  Scenario: Not entitled
    Given an account plugin whose user does not own the title "B001"
    When the host requests the download of "B001"
    Then the plugin rejects with not-entitled
    And the host offers the acquisition methods instead of downloading
