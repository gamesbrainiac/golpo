@release-pipeline @tooling
Feature: Secrets are scoped and never logged
  Mirrors the requirement "Secrets are scoped and never logged" of the release-pipeline spec.

  Scenario: Secrets only in the publish run
    When a build step runs in the release run
    Then it cannot read the signing key or the token

  @wip @OPN-502
  Scenario: Token scope
    When the token is used on the code repository
    Then the request is refused

  @wip @OPN-409
  Scenario: Secret scan of logs
    When the logs of a release and a publish run are scanned
    Then no secret value appears
