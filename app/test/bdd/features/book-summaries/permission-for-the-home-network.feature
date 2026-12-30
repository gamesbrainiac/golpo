# Generated copy of features/book-summaries/permission-for-the-home-network.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries @widget
Feature: Permission for the home network
  Golpo explains why the system asks about the home network before it does, and tells a refusal from a server that is not there.

  Scenario: Explained before the system asks
    When the user tests the connection to a server in the home network and the system wants a permission for it
    Then Golpo explains why before the system asks and before anything is connected to

  Scenario: Not now
    When the user answers the explanation of the home network with "Not now"
    Then the system does not ask, nothing is connected to and nothing is saved

  Scenario: A refusal is not a missing server
    When the user refuses the permission of the system for the home network
    Then the user is told that Golpo may not reach the home network, with a way to the system settings

  Scenario: A refusal that the system does not report
    When the server cannot be reached and the system does not say whether it refused
    Then the user is told both possible reasons, with a way to the system settings
