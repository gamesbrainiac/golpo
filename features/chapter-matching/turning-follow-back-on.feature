@chapter-matching @domain
Feature: Turning follow back on
  The estimated position indicator is a toggle that resumes following.

  @wip @TXT-310
  Scenario: Cover and back to Text
    Given the reader is not following
    When the user switches to Cover and then back to Text
    Then the reader shows the estimated paragraph and following is on
