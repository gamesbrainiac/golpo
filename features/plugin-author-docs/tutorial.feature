@plugin-author-docs @tooling
Feature: Getting-started tutorial
  The tutorial takes an author from an empty machine to a signed hello-search
  plugin, and every command and its shown output is checked.

  @wip @REF-704
  Scenario: Tutorial commands run
    Given the getting-started tutorial
    When CI executes the tutorial's commands in a clean directory
    Then each command succeeds and the resulting package passes `golpo-plugin verify`

  @wip @REF-704
  Scenario: Stale expected output
    Given the getting-started tutorial
    When a command's real output no longer matches the output shown in the tutorial
    Then the tutorial check fails naming the step
