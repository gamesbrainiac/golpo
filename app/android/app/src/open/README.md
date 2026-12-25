# Open flavour source set

Gradle's source set of the `open` product flavour (`app/android/app/build.gradle.kts`, add-open-distribution
task 1.4). Files here are merged into the open builds only (`openDebug`, `openProfile`, `openRelease`), never into
the store builds. Task 1.6 adds the badged open icon here (`res/mipmap-*`, adaptive and monochrome layers).

What must stay out of this folder: development-host code and configuration (it lives in the build-type source
sets `src/debug`, `src/profile` and `src/release`, which serve both flavours alike) and any open-only install
code, which is gated in Dart by the compile-time flavour constants (`app/lib/flavour/flavour.dart`).

The one native exception is the installer lookup (task 1.8): `InstallSourceChannel` and `InstallerLookup` live here, and
the store flavour's `src/store` has a no-op `InstallSourceChannel.register`, so no installer lookup exists in a store
build. Its Kotlin tests are in `src/testOpen`.
