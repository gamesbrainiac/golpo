@release-pipeline @tooling
Feature: Store and open artefacts are built
  Mirrors the requirement "Store and open artefacts are built" of the release-pipeline spec.

  @wip @OPN-414
  Scenario: All artefacts built
    When the build steps finish
    Then the release run holds store and open artefacts for both platforms

  @wip @OPN-414
  Scenario: Store artefact not public
    When the publish step runs
    Then only open-flavour files are attached to the public release

  @wip @OPN-414
  Scenario: Platform build fails
    When the iOS build fails
    Then nothing is published, including the Android assets
