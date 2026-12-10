@mock-store @tooling
Feature: Seeded public-domain catalogue
  A deterministic catalogue of public-domain titles with marketplace availability,
  search, paging and unauthenticated sample clips.

  @wip @REF-404
  Scenario: Search
    Given the mock store is running with its seed data
    When a client searches the catalogue for "dracula" in marketplace "us"
    Then the matching titles are returned for the US marketplace with a credit-eligible flag and no prices

  @wip @REF-404
  Scenario: Unknown marketplace
    Given the mock store is running with its seed data
    When a client searches with marketplace "xx"
    Then the store answers 400 with the error code "unknown-marketplace"

  @wip @REF-404
  Scenario: Sample without sign-in
    Given the mock store is running with its seed data
    When an unauthenticated client requests a title's sample clip
    Then it receives an unencrypted audio clip of at most 60 seconds
