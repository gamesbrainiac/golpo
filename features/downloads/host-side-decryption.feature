@downloads @domain
Feature: Host-side decryption
  Encrypted files are decrypted by the host with a key that only lives in secure storage.

  @wip @SRD-309
  Scenario: Encrypted file decrypts
    Given a download manager with a fake transfer engine
    And a descriptor with "aes-256-ctr", a valid key and IV and the fixture ciphertext
    When the file is downloaded
    Then the library receives plain audio that matches the fixture plaintext

  @wip @SRD-309
  Scenario: Authenticated cipher failure
    Given a download manager with a fake transfer engine
    And an "aes-256-gcm" file that fails tag verification
    When the file is downloaded
    Then the output is deleted
    And the entry shows "Needs attention: Could not unlock this file"

  @wip @SRD-309
  Scenario: Key removed after use
    Given a download manager with a fake transfer engine
    And a descriptor with a content key
    When the download completes or is cancelled
    Then the key is no longer in secure storage

  @wip @SRD-309
  Scenario: Plain descriptor
    Given a download manager with a fake transfer engine
    And a descriptor without a content key
    When the file is downloaded
    Then no decryption step runs
    And the verified file is moved into place

  @wip @SRD-309
  Scenario: Key not in logs
    Given a download manager with a fake transfer engine
    And a descriptor with a content key
    When any entry, notification or log is produced for the download
    Then none contains key or IV bytes
