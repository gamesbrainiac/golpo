@mock-store @tooling
Feature: Licence endpoint delivers the content key
  The licence carries the key, per-file IVs, signed URLs, sizes, digests and expiry,
  and key material appears nowhere else.

  @wip @REF-411
  Scenario: Licence for an owned title
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When an entitled client requests the licence
    Then it receives the key, per-file IVs, file URLs, sizes, digests and expiry

  @wip @REF-411
  Scenario: Refreshing expired URLs
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    And the service issues download URLs that expire after 1 second
    When a client requests the licence again after URLs expired
    Then it receives fresh URLs for the same key and IVs

  @wip @REF-411
  Scenario: Key never logged
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    And the client has requested the licence for the owned title
    When the service's logs are inspected after licence requests
    Then no log line contains key material
