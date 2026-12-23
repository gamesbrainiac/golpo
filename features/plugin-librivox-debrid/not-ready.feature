@plugin-librivox-debrid @tooling
Feature: Not ready yet
  While the provider's copy is incomplete getDownload asks the host to come
  back, with the provider's progress in the message.

  @wip @DBR-404
  Scenario: Progress reported
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider's transfer is at 42%
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30
    And the message contains "42%"

  @wip @DBR-405
  Scenario: TorBox finished but still copying
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox reports download_finished true and download_present false
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30

  @wip @DBR-404
  Scenario: Provider transfer failed
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider reports the transfer as failed
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "network" and the message "TorBox could not fetch this recording"
    And the stored provider id is removed
