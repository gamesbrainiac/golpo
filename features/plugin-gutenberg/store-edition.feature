@plugin-gutenberg @domain
Feature: Project Gutenberg at the first start
  A development build of the store edition offers Project Gutenberg and
  installs nothing. A finished build ignores it, even if its package were in
  the app.

  Scenario: Development build of the store edition offers Gutenberg
    Given a fresh installation of the store edition
    When the store edition launches
    Then Project Gutenberg is offered and not installed

  Scenario: Finished build ignores a Gutenberg package
    Given a finished build whose bundle holds a signed Project Gutenberg package
    When the store edition launches
    Then Project Gutenberg is neither installed nor offered
