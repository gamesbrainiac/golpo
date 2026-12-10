@mock-store @tooling
Feature: States that it implements its own scheme
  The mock store says in /about and on licence responses that it is a Golpo test
  fixture implementing Golpo's own scheme and no third party's DRM.

  @wip @REF-402
  Scenario: About endpoint
    Given the mock store is running with its seed data
    When a client requests "/about"
    Then the response names the service as a Golpo test fixture
    And the response includes the no-third-party-DRM statement

  @wip @REF-411
  Scenario: Licence response header
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When a licence response is returned for the owned title
    Then it carries a header identifying the scheme as "golpo-mock-aes" and the test-only notice
