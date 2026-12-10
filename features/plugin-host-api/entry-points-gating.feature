@plugin-host-api @domain
Feature: Entry points are gated by capability
  The host calls only entry points of capabilities the plugin declared and the
  user has not disabled.

  @wip @PLG-414
  Scenario: Undeclared entry point is never called
    Given a plugin declaring only the capability "search"
    And the plugin also exports the entry point "acquire"
    Then the host never calls the entry point "acquire"
    And the plugin is never offered as an acquisition route

  @wip @PLG-418
  Scenario: Texts entry points need the texts capability
    Given a plugin declaring only the capabilities "search" and "source"
    And the plugin also exports the entry points "searchTexts" and "getTextDownload"
    Then the host never calls the entry point "searchTexts"
    And the host never calls the entry point "getTextDownload"
    And the plugin is never offered as a source of companion texts

  @wip @PLG-418
  Scenario: Disabled texts plugin is not called
    Given a plugin declaring the capability "texts"
    And the user has disabled the plugin
    Then the host does not call the entry point "searchTexts"
    And the host does not call the entry point "getTextDownload"
