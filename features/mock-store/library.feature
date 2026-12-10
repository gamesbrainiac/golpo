@mock-store @tooling
Feature: Owned library and entitlement checks
  The account summary and library list owned titles, entitlement is enforced and
  accounts never see each other's purchases.

  @wip @REF-409
  Scenario: Library lists purchases
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When an account has bought 2 credit-eligible titles
    Then the library lists exactly those two and the account owned count is 2

  @wip @REF-411
  Scenario: Not entitled
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When an account requests the licence for a title it has not bought
    Then the store answers 403 with "not-entitled"

  @wip @REF-409
  Scenario: Accounts are isolated
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the seeded account "other" with 3 credits is signed in
    And the account "reader" has bought 1 credit-eligible title
    When account "other" requests account "reader"'s purchase by id
    Then the store answers 404
