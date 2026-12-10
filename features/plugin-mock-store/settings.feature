@plugin-mock-store @tooling
Feature: Per-plugin settings
  The manifest declares marketplace (us, uk, de; default us) and quality
  (standard, high; default high), both changing store requests, and declares no
  Wi-Fi setting and no setting that affects spend confirmation.

  @wip @REF-513
  Scenario: Quality changes the licence request
    Given the mock store plugin is loaded on the harness
    When quality is "standard" and a descriptor is requested
    Then the licence request asks for the standard rendition and the files are the standard ones

  @wip @REF-513
  Scenario: Defaults
    Given the mock store plugin is loaded on the harness
    When the user has changed nothing
    Then the plugin uses marketplace "us" and quality "high", and its settings screen lists no Wi-Fi option

  @wip @REF-513
  Scenario: No confirmation setting exists
    Given the mock store plugin is loaded on the harness
    When the user opens the plugin's settings and taps Get with a credit
    Then no credit-confirmation option is listed and the host shows its spend confirmation before acquire is called

  @wip @REF-516
  Scenario: Settings screen is accessible
    Given the mock store plugin is loaded on the harness
    When a screen reader user opens the plugin's settings
    Then each setting row has a label and current value, controls are at least 44 pt, and the screen scales to 200% text
