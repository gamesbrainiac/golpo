@text-reader @domain
Feature: Large-book performance on the reference device
  Budgets for the first screen and scrolling are measured on the reference device.

  # The steps are real and pass on the host, but the scenarios stay @owner-run:
  # the second one runs the 30 second performance widget test of the app, so
  # `make bdd` does not. Run them with the tag removed from a copy of this
  # file: cd packages/golpo_core && dart test --timeout 20m
  # test/bdd/domain_features_test.dart --plain-name "Large-book performance on the reference device"

  @owner-run
  Scenario: Open a large book
    Given a 5 MB EPUB with 120 chapters already linked
    When the Text tab opens
    Then the first screen is shown within 1 second

  @owner-run
  Scenario: Scroll stays smooth
    Given a chapter of 100,000 words in the Text tab
    When the user scrolls through the chapter
    Then no frame exceeds the frame budget in the performance test
