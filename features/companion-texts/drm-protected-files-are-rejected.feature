@companion-texts @domain
Feature: DRM-protected files are rejected
  Encrypted or DRM-protected books are rejected with a clear message and Golpo
  never tries to bypass the protection.

  @security
  Scenario: DRM-protected MOBI
    Given the library contains the book "Dracula"
    When the user links a MOBI whose header marks encryption to "Dracula"
    Then the text is rejected with "This book is protected by DRM and cannot be used in Golpo"
    And the book "Dracula" has no linked text

  @security
  Scenario: DRM-protected EPUB
    Given the library contains the book "Dracula"
    When the user links an EPUB whose encryption file declares content encryption other than font obfuscation to "Dracula"
    Then the text is rejected with "This book is protected by DRM and cannot be used in Golpo"

  @security
  Scenario: Obfuscated fonts are allowed
    Given the library contains the book "Dracula"
    When the user links an EPUB whose encryption file lists only font obfuscation to "Dracula"
    Then the book "Dracula" has exactly 1 linked text
    And the obfuscated fonts are ignored
