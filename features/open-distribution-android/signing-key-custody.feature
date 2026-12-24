@open-distribution-android @tooling
Feature: Signing key custody
  The key is owner-held and reachable only from the owner-started publish run.

  @wip @OPN-214
  Scenario: Secret scan of repositories
    When the secret scanner runs over both repositories
    Then it finds no keystore or key password

  @wip @OPN-214
  Scenario: Log hygiene
    When a signing run is inspected
    Then the log shows no key material or password and shows only the certificate fingerprint

  @wip @OPN-214
  Scenario: Signing outside the publish run
    When a pipeline or job other than the owner-triggered publish run executes
    Then the signing step cannot read the key
