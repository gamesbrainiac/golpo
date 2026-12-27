# Generated copy of features/build-flavours/about-states-the-flavour.feature - do not edit; run tools/bdd/sync-features.sh
@build-flavours @widget
Feature: About states the flavour
  Settings, About says "Store edition" or "Open edition" with the version and
  build number and that plugins can be installed from links, reads well with a
  screen reader and reflows at 200% text size.

  Scenario: About in the store edition
    Given the store flavour is running
    When the user opens About
    Then About shows "Store edition", the version and the build number
    And About says plugins can be installed from links
    And About mentions no open distribution channel

  Scenario: About in the open edition
    Given the open flavour is running
    When the user opens About
    Then About shows "Open edition", the version and the build number
    And About says plugins can be installed from links

  Scenario: About at large text
    Given the open flavour is running
    And the system text size is 200 percent
    When the user opens About
    Then the About text reflows without truncation
    And every About action is at least 44 points tall
