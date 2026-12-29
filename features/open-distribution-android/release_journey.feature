@open-distribution-android @tooling @e2e @android
Feature: The first release of Golpo Open on Android, from beginning to end
  The first release is the pre-release v0.1.0-rc.1, made by the owner on the owner's Mac. Nothing is built or signed on
  a hosted service. A pre-release is announced by no app and is not listed in the AltStore source. The specs describe
  each step in its own scenario; these join them and so carry the extra tag. They are the checklist of tasks 5.2 to 5.5
  of add-open-distribution (docs/releasing.md says how each step is done).

  Steps that need the owner (the release key, the publishing token, a tag, a real phone or tablet) are `@owner-run`: a
  person does them and nothing here pretends a tool did. The steps that a command can check against the published
  pre-release, or on the emulator, are `@wip @OPN-505` until task 5.5 makes them run.

  # Tag, build and signing: only the owner, on the owner's Mac (docs/releasing.md: bump and verify, build, signing).
  @extra @owner-run
  Scenario: The owner prepares and signs the first release on the Mac
    When the owner approves the notes, tags the commit as pre-release v0.1.0-rc.1, has it prepared and signs the four APKs with the release key on the Mac
    Then the signed files are the four APKs of the release, and no hosted service built or signed anything

  # The publishing token and the owner's say-so (task 5.2).
  @extra @owner-run
  Scenario: The owner publishes the first release as a pre-release
    When the owner publishes v0.1.0-rc.1 with the publishing token from the Mac
    Then the public releases page shows v0.1.0-rc.1 marked as a pre-release with its four APKs, the IPA, the checksums and the signatures
    And the latest release of the repository is still none

  # `cd tools/release && npm run verify-release -- v0.1.0-rc.1` (task 5.2).
  @extra @wip @OPN-505
  Scenario: A stranger can check the published pre-release
    When the published pre-release v0.1.0-rc.1 is checked the way a stranger would check it
    Then every asset is public, the checksums and signatures verify and every APK carries the published fingerprint
    And the source is unchanged and the secret scan of the releases repository is clean

  # The emulator (task 5.3): the universal APK of the real pre-release next to the store build.
  @extra @wip @OPN-505 @host
  Scenario: The published APK installs next to the store build on the emulator
    Given the store build is installed on the emulator with a book in its library
    When the published APK of v0.1.0-rc.1 for the emulator is installed
    Then the emulator has both Golpo and Golpo Open, each with its own library, and the store build is untouched

  @extra @wip @OPN-505 @host
  Scenario: The app does not announce the pre-release
    Given Golpo Open from the published pre-release runs on the emulator
    When the app checks for an update while the pre-release is the only release
    Then it shows no banner and a manual check says "You have the latest version"

  @extra @wip @OPN-505 @host
  Scenario: The app stays silent after the update check is turned off
    Given Golpo Open from the published pre-release runs on the emulator
    When the check for updates is turned off in its settings
    Then no request goes to the releases repository, also after a restart

  # The key that signs the release is a different key from every build the owner has installed so far.
  @extra @wip @OPN-505 @host
  Scenario: The release APK never goes over an app signed with another key
    Given an open build signed with another key is installed on the emulator with a book in its library
    When the published APK of v0.1.0-rc.1 is installed over it
    Then Android refuses it because the signatures differ and the installed app and its library are untouched

  @extra @owner-run
  Scenario: The owner's tablet keeps its own build
    When the owner decides what to do with the open app already installed on the tablet
    Then the release APK is not installed over it, because that copy has another signature, and its library stays

  # Withdrawal: only the owner, with the token (task 5.4). It makes the release a draft again and deletes nothing.
  @extra @owner-run
  Scenario: The owner withdraws the first release
    When the owner withdraws v0.1.0-rc.1 with the token from the Mac
    Then the release is a draft again and no asset, tag or file of it is deleted

  @extra @wip @OPN-505
  Scenario: The withdrawn pre-release is a draft and nothing else changed
    When the withdrawn pre-release v0.1.0-rc.1 is checked
    Then it is a draft, the latest release and the source are unchanged and no asset was deleted

  @extra @wip @OPN-505 @host
  Scenario: The installed copy survives the withdrawal
    Given Golpo Open from the published pre-release runs on the emulator
    When the pre-release has been withdrawn
    Then the app on the emulator still opens with its library and announces nothing

  # Not before the first stable release: the app announces only a stable release.
  @extra @owner-run
  Scenario: A later stable release is announced by the app
    Given Golpo Open from a pre-release is installed on a device
    When the owner publishes the first stable release
    Then the app shows that version with its notes and a Download button, and downloads nothing until it is tapped
