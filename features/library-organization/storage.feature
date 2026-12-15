@library-organization @domain
Feature: Storage used per book
  The disk space used by each book and by the whole library is shown, without network access.

  @wip @LIB-315
  Scenario: Per book size
    Given the library holds the book "Dune" whose files take 52428800 bytes
    When the user opens the details of "Dune"
    Then the size of "Dune" is shown as "50 MB"

  @wip @LIB-315
  Scenario: Total usage
    Given the library holds the book "Small" taking 10 MB and the book "Large" taking 2 GB
    When the user opens the library storage details
    Then the total usage is shown as "2.01 GB"
    And the books are listed by size as "Large", "Small"

  @wip @LIB-315
  Scenario: Sizes are available offline
    Given the device is offline
    And the library holds the book "Dune" whose files take 52428800 bytes
    When the user opens the library storage details
    Then the size of "Dune" is shown as "50 MB"
    And no network request is made

  @wip @LIB-315
  Scenario: Linked books are counted apart
    Given the library holds the copied book "Dune" of 52428800 bytes and the linked book "Emma" of 104857600 bytes
    When the user opens the library storage details
    Then "Emma" is listed as stored in your files
    And the space Golpo uses is shown as "50 MB"
