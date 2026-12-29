@open-distribution-ios @tooling @e2e @ios
Feature: The first release of Golpo Open on iPhone, from beginning to end
  The first release is the pre-release v0.1.0-rc.1, made by the owner on the owner's Mac. The IPA of it is unsigned: AltStore
  signs it on the iPhone. The AltStore source does not list a pre-release. Nothing is built, signed or published on a
  hosted service. The specs describe each step in its own scenario; these join them and so carry the extra tag. They are
  the checklist of tasks 5.2 to 5.5 of add-open-distribution (docs/releasing.md and docs/installing-open.md say how).

  Steps that need the owner (the publishing token, the owner's iPhone) are `@owner-run`. The steps that a command can
  check against the published pre-release are `@wip @OPN-505` until task 5.5 makes them run.

  @extra @owner-run
  Scenario: The unsigned IPA is part of the first release
    When the owner has the first release prepared and published as pre-release v0.1.0-rc.1 on the Mac
    Then the release holds the unsigned IPA with its checksum and signature, and nothing was signed for Apple

  @extra @wip @OPN-505
  Scenario: The AltStore source does not list the pre-release
    When the AltStore source is read after the pre-release v0.1.0-rc.1 is published
    Then it is unchanged, it lists no version for the pre-release and it still passes the pinned schema

  # Task 5.4: the owner's iPhone and the owner's AltStore.
  @extra @owner-run
  Scenario: The owner adds the source in AltStore on the iPhone
    When the owner adds the source address of the install guide in AltStore on the iPhone
    Then AltStore accepts the source, offers no version of the pre-release, and the owner records what was seen in the install guide

  @extra @owner-run
  Scenario: The owner withdraws the first release
    When the owner withdraws v0.1.0-rc.1 with the token from the Mac
    Then the release is a draft again and no asset, tag or file of it is deleted

  @extra @wip @OPN-505
  Scenario: The AltStore source is the same after the withdrawal
    When the AltStore source is read after the pre-release v0.1.0-rc.1 is withdrawn
    Then it is the same as before the release and it still passes the pinned schema

  # Not before the first stable release.
  @extra @owner-run
  Scenario: A later stable release appears in AltStore
    When the owner publishes the first stable release
    Then the source lists that version first with a download URL to its IPA and AltStore on the iPhone offers it
