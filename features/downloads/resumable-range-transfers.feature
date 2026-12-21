@downloads @domain
Feature: Resumable range transfers
  Files download to part files with HTTP range requests, checked with validators, against the fake range server.

  @wip @SRD-306
  Scenario: Resume after network drop
    Given the fake range server serves a file of 100 MB
    And the connection drops after 60 MB
    When the network returns and the transfer resumes
    Then the next request asks for bytes from 60 MB
    And the file completes with 100 MB

  @wip @SRD-306
  Scenario: Server ignores range
    Given the fake range server serves a file of 100 MB and ignores range requests
    And a part file of 60 MB exists
    When the transfer resumes
    Then the server answers with status 200 and the whole body
    And the part file is truncated
    And the transfer restarts from zero

  @wip @SRD-306
  Scenario: File changed on the server
    Given the fake range server serves a file of 100 MB
    And a part file of 60 MB exists with the validator "v1"
    And the file changes on the server to the validator "v2"
    When the transfer resumes
    Then the part file is discarded
    And the file restarts from zero

  @wip @SRD-306
  Scenario: Retry with backoff
    Given the fake range server serves a file of 100 MB
    And every request fails with a transient network error
    When the transfer runs
    Then the manager retries 5 times with exponential backoff
    And the entry then shows "Needs attention"
