@dev-environment @tooling
Feature: Podman dev container
  The dev image is built with podman and runs the gates against the working tree.

  @host
  Scenario: Containerised check on a clean host
    When a contributor with only podman and make installed runs "make container-check"
    Then the image is built if absent and "make check" runs inside it against the working tree
    And the exit code of the inner command is returned

  @host @android
  Scenario: Building the APK
    When `make container-build-android-store` completes successfully
    Then a debug APK exists at the documented output path

  @host @ios
  Scenario: Building for the simulator
    When `make build-ios-store` runs on a macOS host with the pinned Xcode
    Then an unsigned simulator build of the app is produced

  Scenario: Non-macOS host
    When `make build-ios-store` runs on Linux
    Then it exits non-zero with a message that iOS builds need macOS
