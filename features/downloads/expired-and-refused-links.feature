@downloads @domain
Feature: Expired and refused links
  An expired or refused link is refreshed with getDownload, with limits.

  @wip @SRD-310
  Scenario: Expired before resume
    Given a download manager with a fake transfer engine
    And the download of "Dracula" is paused at a saved offset of 40 MB
    And the descriptor expired
    When the user resumes the download of "Dracula"
    Then getDownload is called first
    And the transfer continues from the saved offset with the new URL

  @wip @SRD-310
  Scenario: Link rejected mid-transfer
    Given a download manager with a fake transfer engine
    And a request returns 403 before expiresAt
    When the transfer runs
    Then the manager refreshes once and retries
    And the entry shows "Needs attention" if the refresh also fails

  @wip @SRD-310
  Scenario: Refresh changes the files
    Given a download manager with a fake transfer engine
    And the refreshed descriptor lists different sizes or a different file count
    When the descriptor is refreshed
    Then the refreshed descriptor is rejected
    And the partial data is kept
    And the entry shows "Needs attention: The store changed this download"

  @wip @SRD-310
  Scenario: Refresh needs sign-in
    Given a download manager with a fake transfer engine
    And getDownload rejects with "auth-required"
    When the descriptor is refreshed
    Then the entry moves to "Needs attention" with the action "Sign in"

  @wip @SRD-310
  Scenario: Refresh returns not-entitled
    Given a download manager with a fake transfer engine
    And getDownload rejects with "not-entitled"
    When the descriptor is refreshed
    Then the entry shows "Needs attention: Not available on this account"
    And the entry does not retry on its own
