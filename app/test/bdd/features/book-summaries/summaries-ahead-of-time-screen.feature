# Generated copy of features/book-summaries/summaries-ahead-of-time-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-summaries @widget
Feature: Summaries ahead of time
  If switched on, Golpo summarises finished chapters while the device charges on an unmetered network, and only with an HTTPS address.

  Scenario: Not over plain HTTP
    When the switch is on, the device charges and the server has an http address in the home network
    Then nothing is sent ahead of time, and the settings say that this needs an HTTPS address
