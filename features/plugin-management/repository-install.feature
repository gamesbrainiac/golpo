@plugin-management @domain
Feature: Install from a repository address
  A GitHub repository address resolves to the package of its latest published
  release, which is then installed like a package URL. The fake release
  server stands in for the repository service and the file host.

  @wip @PLG-516
  Scenario: Repository with one package
    Given the fake release server has the repository "https://github.com/acme/store-plugin" whose latest release "v1.3.0" has one ".golpo" asset
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the host downloads and validates that asset
    And the consent screen names the repository "acme/store-plugin" and the release version "1.3.0"

  @wip @PLG-516
  Scenario: Several packages in the release
    Given the fake release server has the repository "https://github.com/acme/store-plugin" whose latest release "v1.3.0" has the ".golpo" assets "a.golpo" and "b.golpo"
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the host lists the packages "a.golpo" and "b.golpo" by file name
    And nothing is downloaded until the user chooses one

  @wip @PLG-516
  Scenario: No package found
    Given the fake release server has the repository "https://github.com/acme/store-plugin" with no release
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the install is refused with the message "No Golpo plugin was found in this repository's latest release"
    And nothing is staged

  @wip @PLG-516
  Scenario: Repository lookup unavailable
    Given the fake release server limits requests to the repository "https://github.com/acme/store-plugin"
    When the user installs from the repository address "https://github.com/acme/store-plugin"
    Then the host says the repository could not be checked right now
    And Retry is offered

  @wip @PLG-516
  Scenario: Address that is not a repository
    Given the fake release server answers "https://example.org/about" with a web page
    When the user installs from the link "https://example.org/about"
    Then the host explains which kinds of link it accepts
    And nothing is staged
