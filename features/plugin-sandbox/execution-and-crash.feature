@plugin-sandbox @domain
Feature: Off-UI-thread execution and crash containment
  Plugin code never runs on the UI or audio thread, and a fault stays within
  the plugin's own call.

  The first two scenarios need real audio and rendering, so they run on a
  device (task 2.14) and cannot run in a plain host dart test.

  @owner-run @wip @PLG-214
  Scenario: Playback continues during a runaway plugin
    Given audio is playing
    And a plugin that runs the hostile fixture "infinite-loop"
    When the host calls "search" on the plugin
    Then playback continues without gaps
    And the Now Playing controls still respond

  @owner-run @wip @PLG-214
  Scenario: UI stays responsive
    Given a plugin that runs the hostile fixture "infinite-loop"
    When the host calls "search" on the plugin and the call consumes its full CPU budget
    Then the app keeps rendering throughout
    And the app accepts taps throughout

  @wip @PLG-216
  Scenario: Uncaught exception becomes a plugin fault
    Given a plugin that runs the hostile fixture "throws-error"
    And another plugin that runs the hostile fixture "well-behaved"
    When the host calls "search" on the plugin
    Then the call fails with plugin-fault reason "exception"
    And the other plugin's calls still succeed

  @wip @PLG-216
  Scenario: Repeatedly faulting plugin is suspended
    Given a plugin that runs the hostile fixture "throws-error"
    When the plugin faults on 5 calls within 10 minutes
    Then the host suspends the plugin
    And the host stops routing calls to it
    And the plugin list shows it as "Paused after repeated errors"
