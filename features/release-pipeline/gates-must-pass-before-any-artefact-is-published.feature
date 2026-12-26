@release-pipeline @tooling
Feature: Gates must pass before any artefact is published
  Mirrors the requirement "Gates must pass before any artefact is published" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: All gates green
    When every gate passes
    Then the release run proceeds to build artefacts

  @wip @OPN-414
  Scenario: BDD scenario fails
    When one BDD scenario fails on the tagged commit
    Then no artefact is published and the failing scenario is named in the summary

  @wip @OPN-414
  Scenario: Deferred scenarios
    When a scenario of a released capability is marked work in progress
    Then the release run fails
