@plugin-package @domain
Feature: Unpacked package form
  A plugin may be offered as a manifest plus the bundle beside it; it is
  staged like an archive and verified the same way.

  @wip @PLG-114
  Scenario: Well-formed unpacked package is accepted for validation
    Given an unpacked package directory with files:
      | manifest.json |
      | plugin.js     |
      | icon.png      |
      | signature     |
    When the host stages the unpacked package
    Then the files are staged as an archive would be
    And the package proceeds to manifest validation

  @wip @PLG-119
  Scenario: Unpacked package without a signature
    Given an unpacked package directory with files:
      | manifest.json |
      | plugin.js     |
    And the request for "signature" answers not found
    When the host stages the unpacked package
    Then the package is treated as unsigned
    And it can only be installed as unverified

  @wip @PLG-119
  Scenario: Signature request times out
    Given an unpacked package whose manifest and bundle download
    And the request for "signature" times out
    When the host stages the unpacked package
    Then the install fails with error "package.signature-unavailable"
    And nothing is staged

  @wip @PLG-119
  Scenario: Signature server error
    Given an unpacked package whose manifest and bundle download
    And the request for "signature" answers HTTP 503
    When the host stages the unpacked package
    Then the install fails with error "package.signature-unavailable"
    And the package is not shown as unverified

  @wip @PLG-527
  Scenario: Unpacked form in App Store-safe mode
    Given App Store-safe mode is on
    And an unpacked package is offered
    When the host stages the unpacked package
    Then the host refuses it with "Installing plugins from links isn't available in this version"
    And nothing is staged

  @wip @PLG-114
  Scenario: Bundle beside the manifest
    Given a manifest at "https://example.org/p/manifest.json" that names the bundle "plugin.js"
    When the host resolves the bundle
    Then the host fetches "https://example.org/p/plugin.js"

  @wip @PLG-114
  Scenario: Bundle named by an absolute URL
    Given a manifest at "https://example.org/p/manifest.json" that names the bundle "https://evil.example/plugin.js"
    When the host resolves the bundle
    Then the host rejects the package with error "package.bundle-other-host"
    And the host fetches nothing from "evil.example"

  @wip @PLG-114
  Scenario: Parent traversal in the bundle name
    Given a manifest at "https://example.org/p/manifest.json" that names the bundle "../other/plugin.js"
    When the host resolves the bundle
    Then the host rejects the package with error "package.bundle-path-invalid"

  @wip @PLG-114
  Scenario: Bundle file missing
    Given a manifest at "https://example.org/p/manifest.json" that names the bundle "plugin.js"
    And the bundle cannot be found beside it
    When the host resolves the bundle
    Then the host rejects the package with error "package.bundle-missing" naming "plugin.js"

  @wip @PLG-115
  Scenario: Missing hash is rejected
    Given an unpacked package whose manifest has no "bundle.sha256"
    When the host stages the unpacked package
    Then the host rejects the package with error "package.hash-missing"

  @wip @PLG-115
  Scenario: Hash mismatch
    Given an unpacked package whose downloaded bundle differs from the manifest's "bundle.sha256"
    When the host stages the unpacked package
    Then the host rejects the package with error "package.hash-mismatch"
    And the host does not parse the bundle

  @wip @PLG-115
  Scenario: Signed unpacked package
    Given an unpacked package signed by a publisher key the host knows
    When the host verifies the signature
    Then the package is attributed to that publisher

  @wip @PLG-115
  Scenario: Newer API minor
    Given the host supports API "1.3"
    And an unpacked package whose manifest declares apiVersion "1.4"
    When compatibility is checked
    Then the host fails with error "package.api-too-new"

  @wip @PLG-114
  Scenario: Oversized bundle
    Given an unpacked package whose bundle response grows past the 5 MB budget
    When the host stages the unpacked package
    Then the host aborts with error "package.too-large"
    And nothing is staged

  @wip @PLG-114
  Scenario: Oversized manifest
    Given an unpacked package whose manifest response exceeds 256 KB
    When the host stages the unpacked package
    Then the host rejects the package with error "package.too-large"
