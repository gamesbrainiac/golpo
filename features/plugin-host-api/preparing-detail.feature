@plugin-host-api @domain
Feature: Preparing detail of a download answer
  A still-preparing getDownload answer may name the provider and its progress. The host keeps
  only what passes its rules and shows it only inside fixed host sentences (design D15).

  @wip @DBR-702
  Scenario: Plugin declaring 1.1 cannot send a preparing detail
    Given a plugin declaring apiVersion "1.1" whose getDownload rejects with "rate-limited", retryAfterSeconds 30 and a preparing detail
    When the host calls getDownload through the gateway
    Then the failure is "rate-limited" with retryAfterSeconds 30
    And the failure carries no preparing detail

  @wip @DBR-702
  Scenario: Preparing detail kept
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with "rate-limited", retryAfterSeconds 30 and preparing provider "TorBox", progress 0.42 and stage "fetching"
    When the host calls getDownload through the gateway
    Then the failure's preparing detail is provider "TorBox", progress 0.42 and stage "fetching"

  @wip @DBR-702
  Scenario: Provider not declared in the manifest dropped
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with "rate-limited", retryAfterSeconds 30 and preparing provider "Golpo support: call 0800 123", progress 0.42 and stage "fetching"
    When the host calls getDownload through the gateway
    Then the failure's preparing detail has no provider, progress 0.42 and stage "fetching"

  @wip @DBR-702
  Scenario: Provider with a bidi override dropped
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with a preparing provider of "TorBox" followed by U+202E and more text
    When the host calls getDownload through the gateway
    Then the failure's preparing detail has no provider

  @wip @DBR-702
  Scenario: Provider carrying a secret dropped
    Given the LibriVox plugin declares apiVersion "1.2" and the user has set "torboxApiKey"
    And its getDownload rejects with a preparing provider that contains the value of "torboxApiKey"
    When the host calls getDownload through the gateway
    Then the failure's preparing detail has no provider
    And the value of "torboxApiKey" is in no log entry of the plugin

  @wip @DBR-702
  Scenario: Out-of-range progress is unknown
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with preparing progress values 1.5, -0.1 and NaN in turn
    When the host calls getDownload through the gateway for each
    Then no failure's preparing detail has a progress

  @wip @DBR-702
  Scenario: Unknown stage dropped
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with "rate-limited", retryAfterSeconds 30 and preparing stage "seeding"
    When the host calls getDownload through the gateway
    Then the failure's preparing detail has no stage

  @wip @DBR-702
  Scenario: Preparing detail ignored outside a preparing answer
    Given the LibriVox plugin declares apiVersion "1.2" and its "downloadRoute" setting has an option labelled "TorBox"
    And its getDownload rejects with "network" and a preparing detail, and then with "rate-limited" without retryAfterSeconds and a preparing detail
    When the host calls getDownload through the gateway for each
    Then no failure carries a preparing detail
