# Generated copy of features/settings-overview/a-row-says-how-its-section-is-set.feature - do not edit; run tools/bdd/sync-features.sh
@settings-overview @widget
Feature: A row says how its section is set
  Mirrors the requirement "A row says how its section is set" of the settings-overview spec.

  @wip
  Scenario: The state follows a change
    When the listener turns "Download over Wi-Fi only" off on the Downloads page and goes back
    Then the Downloads row says that downloads also use mobile data

  @wip
  Scenario: A problem shows in the row
    When Golpo can no longer open the watched folder
    Then the Watched folder row says so in words

  @wip
  Scenario: A state that cannot be read does not block the page
    When the state of a section cannot be read
    Then its row shows no line and a tap opens its page
