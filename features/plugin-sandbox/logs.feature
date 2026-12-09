@plugin-sandbox @domain
Feature: Per-plugin logs and secret redaction
  The host keeps a bounded structured log per plugin and redacts secrets
  before anything is stored or exported.

  @wip @PLG-216
  Scenario: Plugin log entry recorded
    Given a plugin that runs the hostile fixture "logs-info"
    When the host calls "search" on the plugin
    Then the plugin's log shows "page 2 loaded" with level "info", the call id and entry point "search"

  @wip @PLG-216
  Scenario: Log is bounded
    Given a plugin that runs the hostile fixture "log-flood"
    When the host calls "search" on the plugin
    Then only the most recent 1000 log entries are retained
    And the storage used for logs does not grow further

  @wip @PLG-216
  Scenario: Log viewer is accessible
    Given a plugin that has written log entries
    When a screen reader user opens the plugin log
    Then each entry is announced with its level, time and message
    And the text respects the system text scale

  @wip @PLG-216
  Scenario: Plugin logs its own token
    Given a plugin that runs the hostile fixture "logs-own-token"
    And the plugin's secure storage holds the access token "tok-secret-123"
    When the host calls "search" on the plugin
    Then the stored log entry shows "[redacted]" in place of the token

  @wip @PLG-216
  Scenario: Host fetch logging omits authorization
    Given a plugin that runs the hostile fixture "authorized-fetch"
    When the host calls "search" on the plugin
    Then the log entry for the fetch shows the URL and status
    And the "Authorization" header value is shown as "[redacted]"
