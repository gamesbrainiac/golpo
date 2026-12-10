@plugin-gutenberg @tooling
Feature: Gutenberg format mapping
  Each ebook lists the formats the catalogue offers, mapped to epub, mobi
  and txt, with the EPUB variant chosen by the images setting.

  @wip @TXT-408
  Scenario: Three formats
    Given the Gutenberg plugin is loaded on the harness
    When an ebook offers EPUB with images, Kindle and plain text
    Then its item lists epub labelled "EPUB with images", mobi labelled "Kindle (MOBI)" and txt labelled "Plain text"

  @wip @TXT-408
  Scenario: Images turned off
    Given the Gutenberg plugin is loaded on the harness
    And the Gutenberg setting "EPUB without images" is on
    When the same ebook is searched on Gutenberg
    Then epub is labelled "EPUB without images" and its descriptor points to that variant

  @wip @TXT-408
  Scenario: Unmappable format only
    Given the Gutenberg plugin is loaded on the harness
    When an ebook offers only formats outside EPUB, MOBI and TXT
    Then that ebook is not returned by Gutenberg
