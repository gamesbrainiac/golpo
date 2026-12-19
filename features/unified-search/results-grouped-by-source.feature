@unified-search @domain
Feature: Results grouped by source
  Results form one section per source, the library first and then the plugins in
  the user's plugin order.

  @wip @SRD-104
  Scenario: Library first
    Given the library contains the book "Dracula"
    And the library answers after 500 ms
    And the enabled search plugin "Fast Store" that answers after 40 ms
    When the user searches "dracula"
    And 1 seconds pass on the search clock
    Then the sections are ordered "In your library" then "Fast Store"
