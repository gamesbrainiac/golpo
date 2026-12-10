@plugin-host-api @domain
Feature: Text download descriptor contract
  getTextDownload(id, format) returns exactly one HTTPS file on the plugin's
  allowlist, never a content key and never more than 100 MB.

  @wip @PLG-418
  Scenario: Valid text descriptor
    Given a plugin allowed to fetch from "gutenberg.org"
    And the plugin returns one HTTPS file on "gutenberg.org" with a size and the format "epub"
    When the host requests the text download of "pg345" as "epub"
    Then the host accepts the text descriptor for hand-off to the download pipeline

  @wip @PLG-418
  Scenario: Descriptor with a content key is rejected
    Given a plugin allowed to fetch from "gutenberg.org"
    And the text descriptor includes a content key
    When the host requests the text download of "pg345" as "epub"
    Then the host rejects it with plugin-fault reason "invalid-descriptor"
    And the host stores no key

  @wip @PLG-418
  Scenario: Text file URL outside the allowlist
    Given a plugin allowed to fetch from "gutenberg.org"
    And the text descriptor's file is on the domain "evil.example"
    When the host requests the text download of "pg345" as "epub"
    Then the host rejects it with plugin-fault reason "invalid-descriptor"

  @wip @PLG-418
  Scenario: Unknown or mismatched format is rejected
    Given a plugin allowed to fetch from "gutenberg.org"
    And the text descriptor's format is "pdf" or "txt" although "epub" was requested
    When the host requests the text download of "pg345" as "epub"
    Then the host rejects it with plugin-fault reason "invalid-descriptor"

  @wip @PLG-418
  Scenario: Oversize file is rejected
    Given a plugin allowed to fetch from "gutenberg.org"
    And the text descriptor declares a size above 100 MB
    When the host requests the text download of "pg345" as "epub"
    Then the host rejects it with plugin-fault reason "invalid-descriptor"
    And the host downloads nothing

  @wip @PLG-418
  Scenario: More than one file is rejected
    Given a plugin allowed to fetch from "gutenberg.org"
    And the text descriptor lists two files
    When the host requests the text download of "pg345" as "epub"
    Then the host rejects it with plugin-fault reason "invalid-descriptor"

  @wip @PLG-418
  Scenario: Format not offered
    Given a plugin whose text "pg345" has no "mobi" format
    When the host requests the text download of "pg345" as "mobi"
    Then the plugin rejects with not-entitled reason "not-found"
    And the host shows the message "This format is not available"

  @wip @PLG-418
  Scenario: Expired link refreshed
    Given a plugin whose text descriptor expires within 60 seconds of the download starting
    When the host starts the text download of "pg345" as "epub"
    Then the host requests a fresh text descriptor before transferring
