@text-reader @domain
Feature: Ebook content is never executed or fetched
  The converter drops scripts, handlers and remote resources so the model cannot
  express them.

  @security
  Scenario: Script in an EPUB
    Given an XHTML file with a script element and an onclick handler
    When the EPUB is converted
    Then neither the script nor the handler is in the model
    And the visible text still renders

  @security
  Scenario: Remote image
    Given a chapter that references "https://tracker.example/pixel.gif"
    When the EPUB is converted
    Then no network request is made
    And the model has no image block for it
