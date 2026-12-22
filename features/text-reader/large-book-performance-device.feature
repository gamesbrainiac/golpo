@text-reader @domain
Feature: Large-book performance on the reference device
  Budgets for the first screen and scrolling are measured on the reference device.

  @owner-run @wip @TXT-219
  Scenario: Open a large book
    Given a 5 MB EPUB with 120 chapters already linked
    When the Text tab opens
    Then the first screen is shown within 1 second

  @owner-run @wip @TXT-219
  Scenario: Scroll stays smooth
    Given a chapter of 100,000 words in the Text tab
    When the user scrolls through the chapter
    Then no frame exceeds the frame budget in the performance test
