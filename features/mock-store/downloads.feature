@mock-store @tooling
Feature: Encrypted downloads with expiring URLs
  Owned titles are served as per-chapter AES-256-CTR files under a per-purchase key,
  over signed expiring URLs that support range requests.

  @wip @REF-411
  Scenario: Download and decrypt
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When a client downloads a file with its signed URL and decrypts it with the purchase key and IV
    Then the result is the original audio and matches the catalogue's chapter

  @wip @REF-411
  Scenario: Ciphertext differs per purchase
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the seeded account "other" with 3 credits is signed in
    When two accounts buy the same title
    Then their encrypted files differ and each key decrypts only its own

  @wip @REF-411
  Scenario: Expired URL
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    And the service issues download URLs that expire after 1 second
    When a client uses a download URL after it expired
    Then the store answers 403 with "url-expired"

  @wip @REF-411
  Scenario: Range request
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    When a client requests bytes from the middle of an encrypted file
    Then the store answers 206 with exactly that range
