@companion-texts @domain
Feature: Archive safety for EPUB files
  EPUB archives are read with a strict reader that refuses hostile entries and
  never writes outside a staging area.

  @security
  Scenario: Path traversal entry
    Given the library contains the book "Dracula"
    When the user links an EPUB that contains an entry named "../../x.xhtml" to "Dracula"
    Then the text is rejected as unsafe
    And nothing is written outside the staging area

  @security
  Scenario: Zip bomb
    Given the library contains the book "Dracula"
    When the user links an EPUB that would expand beyond 400 MB to "Dracula"
    Then reading stops at the limit
    And the text is rejected with "This file looks unsafe"
    When the user links an EPUB with a compression ratio above 200 to 1 to "Dracula"
    Then the text is rejected with "This file looks unsafe"

  @security
  Scenario: Entity expansion
    Given the library contains the book "Dracula"
    When the user links an EPUB whose only chapter declares recursive XML entities to "Dracula"
    Then parsing is refused for that file without expanding the entities
    And the text is rejected with "This book could not be read"
