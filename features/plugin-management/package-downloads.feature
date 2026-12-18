@plugin-management @domain
Feature: Package downloads follow secure redirects
  A package URL may redirect through hosts, but only over HTTPS, only to
  public addresses, within five hops and within the size limit. The package
  is validated after the last response has been fully downloaded.

  @wip @PLG-515
  Scenario: Release asset redirect
    Given the fake release server serves a valid package behind 2 HTTPS redirects
    When the user installs from the package URL "https://example.org/dl/hop1"
    Then the host follows 2 redirects and downloads the package
    And the host validates the downloaded package
    And the consent screen is shown for the package

  @wip @PLG-515
  Scenario: Redirect to an insecure address
    Given the fake release server redirects the package URL to "http://files.example.org/store.golpo"
    When the user installs from the package URL "https://example.org/dl/store.golpo"
    Then the install is refused with the message "Plugins can only be downloaded over a secure connection"
    And no request is made to "files.example.org"
    And nothing is staged

  @wip @PLG-515
  Scenario: Too many redirects
    Given the fake release server redirects the package URL 6 times
    When the user installs from the package URL "https://example.org/dl/hop1"
    Then the install is refused with a message that the link could not be followed
    And nothing is staged

  @wip @PLG-515
  Scenario: Oversized download
    Given the fake release server answers the package URL with a body beyond the package size limit
    When the user installs from the package URL "https://example.org/dl/big.golpo"
    Then the download is aborted before the package is validated
    And nothing is staged
