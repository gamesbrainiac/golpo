@text-reader @domain
Feature: EPUB rendering
  An EPUB is converted from its spine in reading order to the internal text model;
  unsupported styling is ignored without error.

  @wip @TXT-204
  Scenario: Basic book
    Given the sample Gutenberg-style EPUB
    When the EPUB is converted
    Then the chapters are in spine order
    And they contain headings, paragraphs and italic spans

  @wip @TXT-223
  Scenario: Unsupported styling
    Given an EPUB whose style sheet uses CSS floats and absolute positioning
    When the EPUB is converted
    Then its text is a single column of ordinary blocks
    And no error is reported

  @wip @TXT-205
  Scenario: Images
    Given an EPUB whose chapter has an inline illustration with alternative text "A lighthouse"
    When the EPUB is converted
    Then the chapter has an image block with the alternative text "A lighthouse"
    And the image is scaled to fit the column width

  @wip @TXT-203
  Scenario: Fixed-layout EPUB
    Given an EPUB that declares a fixed layout
    When the EPUB is converted
    Then its content documents become reflowable chapters
    And its images are placed in reading order
