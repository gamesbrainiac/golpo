# Generated copy of features/follow-the-audio/a-map-on-request.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: A map on request
  Mirrors the requirement "A map on request" of the follow-the-audio spec.

  @wip
  Scenario: Following starts at the listener's place
    When the listener asks for a map in the middle of a book on battery
    Then the part from the listener's place on is made first and the text follows there while the rest is made

  @wip
  Scenario: The listener stops the work
    When the listener stops a map
    Then the work ends, what is done stays usable and it does not start by itself on battery
