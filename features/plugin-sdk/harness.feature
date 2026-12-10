@plugin-sdk @tooling
Feature: Local harness with the app's engine and limits
  The harness runs a plugin bundle in the app's pinned QuickJS engine with the
  shared limits and the same rules for returned values.

  @wip @REF-111
  Scenario: Same limits as the app
    Given a test plugin whose "search" runs:
      """
      while (true) {}
      """
    When the harness calls "search"
    Then the harness aborts the call with "plugin-fault" reason "cpu-limit"

  @wip @REF-111
  Scenario: No ambient authority
    Given a test plugin whose "search" runs:
      """
      host.log.info('ambient:fetch=' + typeof globalThis.fetch);
      host.log.info('ambient:require=' + typeof globalThis.require);
      host.log.info('ambient:process=' + typeof globalThis.process);
      """
    When the harness calls "search"
    Then the output names "ambient:fetch=undefined"
    And the output names "ambient:require=undefined"
    And the output names "ambient:process=undefined"

  @wip @REF-111
  Scenario: Getter in a result is rejected
    Given a test plugin whose "search" runs:
      """
      return { items: [{ id: 'b1', get title() { return 'A Book'; } }], nextPage: null };
      """
    When the harness calls "search"
    Then the harness rejects the result naming the accessor property "title"
