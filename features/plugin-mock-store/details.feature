@plugin-mock-store @tooling
Feature: Details and acquire methods
  getDetails adds description, chapters, series, the store's sample address and
  the total size of the selected quality, and offers the credit method only
  when the title is credit-eligible and the account has a credit.

  @wip @REF-508
  Scenario: Credit offered
    Given the mock store plugin is loaded on the harness
    When a signed-in user with credits views a credit-eligible title
    Then acquireMethods is ["credit"] and no price is returned

  @wip @REF-508
  Scenario: Sample and size in details
    Given the mock store plugin is loaded on the harness
    When the host requests details of a catalogue title
    Then they include a sampleUrl on "mock-store.golpo.test" and the total sizeBytes

  @wip @REF-508
  Scenario: No credits left
    Given the mock store plugin is loaded on the harness
    When the account has 0 credits
    Then acquireMethods is empty and no price or purchase route is offered

  @wip @REF-508
  Scenario: Already owned
    Given the mock store plugin is loaded on the harness
    When the title is owned
    Then acquireMethods is empty and availability is "owned"
