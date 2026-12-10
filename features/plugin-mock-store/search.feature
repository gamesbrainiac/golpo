@plugin-mock-store @tooling
Feature: Search with availability
  search queries the catalogue of the configured marketplace and reports each
  title as owned or as costing one credit, omits titles this account cannot
  get, never returns a price and works signed out.

  @wip @REF-507
  Scenario: Mixed availability
    Given the mock store plugin is loaded on the harness
    When a signed-in user searches and one result is owned, one is credit-eligible and one is not credit-eligible
    Then the owned and credit-eligible items show "owned" and { credits: 1 } and the other is omitted

  @wip @REF-507
  Scenario: Signed-out search
    Given the mock store plugin is loaded on the harness
    When no account is signed in
    Then search still returns results with credit availability and no price

  @wip @REF-507
  Scenario: Marketplace respected
    Given the mock store plugin is loaded on the harness
    When the marketplace setting is "uk"
    Then the results come from the UK marketplace catalogue and contain no prices
