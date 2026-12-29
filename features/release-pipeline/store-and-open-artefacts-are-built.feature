@release-pipeline @tooling
Feature: Store and open artefacts are built
  Mirrors the requirement "Store and open artefacts are built" of the release-pipeline spec.

  Scenario: All artefacts built
    When the build steps finish
    Then the release run holds store and open artefacts for both platforms

  @wip @OPN-409
  Scenario: Store artefact not public
    When the publish step runs
    Then only open-flavour files are attached to the public release

  Scenario: Platform build fails
    When the iOS build fails
    Then nothing is published, including the Android assets
