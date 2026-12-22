@text-reader @domain
Feature: MOBI rendering
  A non-DRM MOBI is converted to the same internal text model as an EPUB; an
  undecodable MOBI is rejected at link time.

  @wip @TXT-208
  Scenario: MOBI opens like EPUB
    Given the sample non-DRM MOBI of a novel
    When the MOBI is linked
    Then the text has the same chapters and images in the same model as an EPUB

  @wip @TXT-208
  Scenario: MOBI without a table of contents
    Given a MOBI with no table of contents but headings and page breaks
    When the MOBI is converted
    Then the chapters are detected from the headings and page breaks
    And a MOBI with neither falls back to the TXT heuristics

  @wip @TXT-207
  Scenario: Undecodable MOBI
    Given a MOBI that uses an unsupported compression scheme
    When the MOBI is linked
    Then linking fails with "This MOBI file uses an unsupported format"
    And nothing is linked
