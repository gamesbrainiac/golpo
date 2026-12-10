@plugin-host-api @domain
Feature: Error taxonomy
  Plugins signal failure with host.PluginError and one of five codes; each code
  maps to a distinct host behaviour and user message.

  @wip @PLG-414
  Scenario: Rate limit honoured
    Given a plugin that throws rate-limited with a retry delay of 60 seconds
    When the host calls the entry point "search" on the plugin
    Then the host does not call that entry point again for 60 seconds
    And the host shows the message "Try again in a minute"

  @wip @PLG-414
  Scenario: Auth required prompts sign-in
    Given an account plugin that throws auth-required
    When the host calls the entry point "getAccount" on the plugin
    Then the host shows the plugin's account as needing sign-in
    And the host offers the action "Sign in"

  @wip @PLG-414
  Scenario: Unknown error normalised
    Given a plugin that throws the string "oops"
    When the host calls the entry point "search" on the plugin
    Then the host reports plugin-fault reason "exception"

  @wip @PLG-414
  Scenario: Plugin message is not trusted as markup
    Given a plugin whose error message contains HTML or a URL
    When the host calls the entry point "search" on the plugin
    Then the host displays the message as plain text, truncated to 200 characters
    And the message is attributed to the plugin
