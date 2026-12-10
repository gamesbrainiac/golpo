@mock-store @tooling
Feature: TLS and reachable development address
  The mock store serves HTTPS under mock-store.golpo.test with a certificate from a
  repository-generated development CA that only development builds trust.

  @wip @REF-414
  Scenario: Development build reaches the store
    Given the mock store is running with its seed data
    When a debug build with the development mapping calls the store host name
    Then the request reaches the container over TLS validated against the development CA

  @wip @REF-419
  Scenario: Download engine reaches the store
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When a development build on the Android emulator downloads a licensed file from "mock-store.golpo.test"
    Then the native download engine connects over TLS validated against the development CA

  @wip @REF-419
  Scenario: Sign-in browser reaches the store
    Given the mock store is running with its seed data
    When a development build opens the mock store's sign-in page on the emulator or simulator
    Then the page loads over TLS without a certificate warning

  @wip @REF-415
  Scenario: Release build cannot reach it
    Given the mock store is running with its seed data
    When a release build's plugin fetches the mock store host name in the same environment
    Then the host refuses the connection, either with "address-not-allowed" or as an untrusted certificate
