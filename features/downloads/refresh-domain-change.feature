@downloads @domain
Feature: A refresh that moves a file to another domain
  Bytes that came from one domain are never continued from another.

  @wip @DBR-205
  Scenario: Route changed mid-download
    Given a download manager with a fake transfer engine
    And files 1 to 4 are complete and file 5 is half downloaded from "archive.org"
    When a refresh gives file 5 a URL on "energycdn.com"
    Then file 5 starts again from byte 0
    And files 1 to 4 stay complete
