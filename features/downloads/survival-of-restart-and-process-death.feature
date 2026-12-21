@downloads @domain
Feature: Survival of restart and process death
  State survives restart, process death and reboot without duplicate or lost files.

  @wip @SRD-313
  Scenario: Process killed mid-file
    Given a download manager with a fake transfer engine
    And the process dies at 60 MB of a file
    When the app launches again
    Then the manager reconciles the part file length
    And the transfer continues from there

  @wip @SRD-313
  Scenario: Part file missing
    Given a download manager with a fake transfer engine
    And the database says a file is partial but its part file is gone
    When the app launches again
    Then the file restarts from zero
    And the entry does not fail

  @wip @SRD-313
  Scenario: Reboot
    Given a download manager with a fake transfer engine
    And the device reboots with paused and active entries
    When the app launches again
    Then paused entries stay paused
    And active entries resume when allowed

  @wip @SRD-313
  Scenario: Native finish while app was dead
    Given a download manager with a fake transfer engine
    And the system finished a file transfer while the app process was not running
    When the app starts
    Then the file is verified, decrypted and recorded exactly once
