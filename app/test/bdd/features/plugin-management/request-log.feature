# Generated copy of features/plugin-management/request-log.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Requests in the activity log
  The activity log shows the requests made for a plugin, narrows the list to
  them, opens one in full, exports them with a warning and clears them.

  Scenario: Failed requests only
    Given the activity log of a plugin holds 10 requests, 2 of them failed, and 3 messages
    When the user narrows the activity log to failed requests
    Then exactly the 2 failed requests are listed

  Scenario: Entry opened in full
    Given the activity log of a plugin holds a failed request
    When the user opens that request at 320 points width and 200 percent text
    Then its address, status, duration and cause can be read without cutting
    And a screen reader reads them in that order

  Scenario: Export with a warning
    Given the activity log of a plugin holds contents from the detailed log
    When the user exports the activity log
    Then Golpo first says that it may hold personal data
    And the exported file holds every entry shown

  Scenario: Log cleared
    Given the activity log of a plugin holds 10 requests, 2 of them failed, and 3 messages
    When the user clears the activity log and confirms
    Then its messages and request entries are gone
