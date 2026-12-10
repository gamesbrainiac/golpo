@plugin-mock-store @tooling
Feature: Protected download descriptor and expiring URLs
  getDownload requests the licence of an owned title and maps it to one file
  per chapter with digests, the AES-256-CTR content key with per-file IVs and
  the licence expiry. It never downloads or decrypts, never logs the key and
  asks for a fresh licence once the earlier URLs expired.

  @wip @REF-510
  Scenario: Owned title descriptor
    Given the mock store plugin is loaded on the harness
    When the host requests the download of an owned title
    Then the descriptor carries the files, digests, chapters, key, IVs and expiry

  @wip @REF-510
  Scenario: Not owned
    Given the mock store plugin is loaded on the harness
    When the store answers not-entitled
    Then the mock store plugin rejects with "not-entitled" and the host offers acquisition

  @wip @REF-510
  Scenario: Key absent from logs
    Given the mock store plugin is loaded on the harness
    When a descriptor is produced
    Then no plugin log entry contains the key or IV values

  @wip @REF-510
  Scenario: Fresh URLs on resume
    Given the mock store plugin is loaded on the harness
    When the host requests a descriptor for a title whose earlier URLs expired
    Then it receives new URLs, the same key and a later expiresAt
