# Generated copy of features/text-reader/screen-reader-support-and-text-scaling.feature - do not edit; run tools/bdd/sync-features.sh
@text-reader @widget
Feature: Screen reader support and text scaling
  The reader exposes headings, images and chapter changes to a screen reader and
  survives large system text.

  @wip
  Scenario: Headings navigable
    Given a screen reader is on
    And the Text tab is open on a text with chapter and section headings
    When a screen reader user navigates by heading
    Then each chapter and section heading is reachable as a heading

  @wip
  Scenario: Chapter change announced
    Given a screen reader is on
    And the Text tab is open on chapter 6 of a text
    When the Text tab moves to chapter 7 titled "The Letter"
    Then a polite announcement states "Chapter 7, The Letter"

  @wip
  Scenario: Large system text
    Given the text scale is 200 percent
    When the Text tab is open
    Then the transport controls remain visible
    And the text area scrolls

  @wip
  Scenario: Image without alt text
    Given the Text tab shows an image without alternative text as the 2nd image
    When a screen reader focuses the image
    Then it is exposed as "Illustration 2"
