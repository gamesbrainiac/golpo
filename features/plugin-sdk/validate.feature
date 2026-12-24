@plugin-sdk @tooling
Feature: Manifest validation matches the app
  golpo-plugin validate applies the app's manifest rules, error codes and
  one-pass reporting, checked against shared vectors.

  Scenario: Same errors as the app
    Given a plugin project declaring the capabilities "search"
    And the manifest sets "id" to "My Plugin"
    And the manifest is missing "version"
    When the author runs "golpo-plugin validate"
    Then the output lists "manifest.invalid-field" and "manifest.missing-field" together
    And the output lists exactly the error codes the app reports for the shared vector "multiple-errors-in-one-pass"

  Scenario: Shared vectors stay in sync
    Given a vector in the shared set that the SDK validator disagrees with
    When the shared vector tests run in the SDK
    Then the run fails naming the vector "disagreeing-vector"
