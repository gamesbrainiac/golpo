@plugin-sdk @tooling
Feature: Typed host API and entry points
  The SDK publishes TypeScript types for host API 1.0 and every entry point, gated
  by the capabilities and API minor a plugin declares.

  Scenario: Valid plugin compiles
    Given a plugin project declaring the capabilities "search"
    And the source implements "search" with a valid result
    And the source implements "getDetails" with a valid result
    When the author type-checks the project
    Then the type check succeeds

  Scenario: Wrong result shape is a compile error
    Given a plugin project declaring the capabilities "search"
    And the source implements "search" returning an item without "title"
    When the author type-checks the project
    Then the type check fails
    And the output names "title"

  Scenario: Sign-in needs the account capability
    Given a plugin project declaring the capabilities "search"
    And the source calls "host.auth.openSignIn('https://example.org/login')"
    When the author type-checks the project
    Then the type check fails
    And the output names "auth" and "account"

  Scenario: Acquire receives the confirmation token
    Given a plugin project declaring the capabilities "search, source, account"
    And the source implements "acquire" so that its third parameter is exactly typed as "{ confirmationToken: string }"
    When the author type-checks the project
    Then the type check succeeds

  Scenario: Member outside the declared API minor
    Given a plugin project declaring the capabilities "search"
    And the manifest sets "apiVersion" to "1.0"
    And the source uses a member introduced after API minor "1.0"
    When the author type-checks the project
    Then the type check fails
    And the output names "pretendClipboard" and "1.1"
