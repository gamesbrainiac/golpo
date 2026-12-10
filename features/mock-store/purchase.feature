@mock-store @tooling
Feature: Credits and purchase
  Accounts hold integer credits and no money; purchases are credit-only and idempotent.

  @wip @REF-408
  Scenario: Buy with a credit
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When an account with 3 credits buys a credit-eligible title with method "credit"
    Then the balance becomes 2 and the title is owned

  @wip @REF-408
  Scenario: Insufficient credits
    Given the mock store is running with its seed data
    And the seeded account "empty" with 0 credits is signed in
    When an account with 0 credits buys with method "credit"
    Then the store answers 402 with "insufficient-credits", nothing is deducted and the title is not owned

  @wip @REF-408
  Scenario: Money method rejected
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When a client buys a title with method "money"
    Then the store answers 400 with "unsupported-method", nothing is deducted and the title is not owned

  @wip @REF-408
  Scenario: Idempotent retry
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When the same idempotency key is sent twice
    Then the second response returns the first purchase and the balance is deducted once

  @wip @REF-408
  Scenario: Already owned
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When an account buys a title it already owns
    Then the store answers 409 with "already-owned" and charges nothing
