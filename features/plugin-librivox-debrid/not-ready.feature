@plugin-librivox-debrid @tooling
Feature: Not ready yet
  While the provider's copy is incomplete getDownload asks the host to come
  back, with the provider's progress in the message.

  Scenario: Progress reported
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider's transfer is at 42%
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30
    And the message contains "42%"

  Scenario: TorBox finished but still copying
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox reports download_finished true and download_present false
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30

  Scenario: Provider transfer failed
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and the provider reports the transfer as failed
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "network" and the message "TorBox could not fetch this recording"
    And the stored provider id is removed

  Scenario: Premiumize progress and name reported
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and Premiumize reports the transfer "running" at progress 0.4 with the message "from 0 peer"
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30
    And the preparing detail is provider "Premiumize", progress 0.4 and stage "fetching"

  Scenario: TorBox progress and name reported
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox reports download_state "downloading" at progress 0.4
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30
    And the preparing detail is provider "TorBox", progress 0.4 and stage "fetching"

  Scenario: TorBox copying reported as finalising
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox reports download_finished true and download_present false
    When the host calls getDownload for a 12-section recording
    Then the preparing detail is provider "TorBox" and stage "finalising", with no progress

  Scenario: Premiumize copying reported as finalising
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and Premiumize reports the transfer "running" with the message "File 2 of 3 uploaded"
    When the host calls getDownload for a 12-section recording
    Then the preparing detail is provider "Premiumize" and stage "finalising", with no progress

  Scenario: Queued transfer reported as queued
    Given the LibriVox plugin is loaded on the harness
    And the download route is "premiumize" and Premiumize reports the transfer "queued"
    When the host calls getDownload for a 12-section recording
    Then the preparing detail is provider "Premiumize" and stage "queued", with no progress

  Scenario: TorBox transfer stalled part way keeps its figure
    Given the LibriVox plugin is loaded on the harness
    And the download route is "torbox" and TorBox reports download_state "stalled (no seeds)" at progress 0.936
    When the host calls getDownload for a 12-section recording
    Then getDownload rejects with "rate-limited" and retryAfterSeconds 30
    And the preparing detail is provider "TorBox", progress 0.936 and stage "queued"

  Scenario: Preparing detail carries nothing else
    Given the LibriVox plugin is loaded on the harness
    When every fixture flow that rejects with a preparing detail runs
    Then each preparing detail has only the members provider, progress and stage
    And each preparing detail's provider is an option label of the manifest's downloadRoute setting
    And no preparing detail value contains the key, a URL, a provider id or a provider message
