@downloads @domain
Feature: Size and checksum verification
  A completed file must match its declared size and hash; an overrun aborts the transfer.

  @wip @SRD-308
  Scenario: Checksum matches
    Given a download manager with a fake transfer engine
    And a file with the expected size and hash
    When the file completes
    Then it is marked verified
    And the next file starts

  @wip @SRD-308
  Scenario: Checksum mismatch
    Given a download manager with a fake transfer engine
    And a file whose hash differs twice in a row
    When the file completes both times
    Then the file is deleted
    And the entry shows "Needs attention: File failed verification" with the action "Retry"

  @wip @SRD-306
  Scenario: Server sends too much
    Given the fake range server serves a file of 100 MB declared as 90 MB
    When the transfer runs
    Then the transfer is aborted at the declared size plus one byte
    And the file is discarded

  @wip @SRD-306
  Scenario: Server sends too little
    Given the fake range server serves a file of 100 MB and closes cleanly after 80 MB
    When the transfer runs
    Then the file is treated as interrupted and resumed
    And the file is not marked complete
