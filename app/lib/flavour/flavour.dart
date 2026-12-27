/// The build flavour (add-open-distribution design D1, task 1.2).
///
/// Golpo builds two flavours from one codebase: `store` (App Store and Play)
/// and `open` (open distribution). They differ in how the app is distributed
/// and updated, in their identity, in their sign-in callback address and in
/// whether the bundled plugins are installed or offered at the first start;
/// both install any plugin (open-store-plugins design D1). The flavour is
/// fixed when the app is compiled: everything here is a compile-time constant
/// read from build defines, so no setting, plugin, server answer or deep link
/// can change it at run time.
///
/// The defines, read here only:
/// - `GOLPO_FLAVOUR`: `store` or `open`. The plugin host knows no flavour; the
///   app passes it what it needs ([Flavour.signIn]).
/// - `GOLPO_RELEASES_REPO`: the public releases repository (`owner/name`),
///   open flavour only.
///
/// The rule ([flavourDefinesProblem]): `store` takes no `GOLPO_RELEASES_REPO`,
/// and any name but `store` and `open` is refused. An absent (or empty)
/// `GOLPO_FLAVOUR` is treated as `open` under the same rule: that is what
/// plain `flutter test` and an unflavoured `flutter run` compile. Refusing an
/// unflavoured build is the build targets' job (tools/lib/flavour.sh).
///
/// A build whose defines break the rule does not compile:
/// [golpoFlavourDefinesCheck] then divides by zero during constant
/// evaluation, in every build mode (an `assert` would vanish from release
/// builds). [checkFlavourDefines], called first in `main`, repeats the check
/// at run time with a readable message.
library;

import 'package:golpo_plugin_host/golpo_plugin_host.dart' show SignInFlavour;

/// The two build flavours.
enum Flavour {
  /// App Store and Play.
  store(signIn: SignInFlavour.store),

  /// Open distribution (GitHub Releases, AltStore).
  open(signIn: SignInFlavour.open);

  const Flavour({required this.signIn});

  /// Whose sign-in callback scheme this flavour uses. The Android build
  /// registers the same scheme (`golpoCallbackScheme` in
  /// `app/android/app/build.gradle.kts`); iOS registers none.
  final SignInFlavour signIn;
}

/// The raw `GOLPO_FLAVOUR` define; empty when the build passed none.
const String golpoFlavourDefine = String.fromEnvironment('GOLPO_FLAVOUR');

/// The raw `GOLPO_RELEASES_REPO` define; empty when the build passed none.
const String golpoReleasesRepoDefine = String.fromEnvironment(
  'GOLPO_RELEASES_REPO',
);

/// Whether the build named its flavour. A build that did not is
/// [Flavour.open].
const bool golpoFlavourNamed = golpoFlavourDefine != '';

/// Whether the defines follow the rule of this library's comment. Keep it
/// equal to `flavourDefinesProblem(...) == null` (the tests check both).
const bool golpoFlavourDefinesAgree = golpoFlavourDefine == 'store'
    ? golpoReleasesRepoDefine == ''
    : golpoFlavourDefine == 'open' || golpoFlavourDefine == '';

/// Fails compilation when [golpoFlavourDefinesAgree] is false: constant
/// evaluation of `1 ~/ 0` is a compile error in every build mode. Its
/// message points at the line below.
const int golpoFlavourDefinesCheck = golpoFlavourDefinesAgree
    ? 0
    : 1 ~/ 0; // GOLPO_FLAVOUR / GOLPO_RELEASES_REPO disagree

/// This build's flavour.
const Flavour golpoFlavour = golpoFlavourDefine == 'store'
    ? Flavour.store
    : Flavour.open;

/// The releases repository (`owner/name`) of an open build, or null when
/// the build passed none. Always null in a store build (it cannot compile
/// with one).
const String? golpoReleasesRepo =
    golpoFlavourDefine != 'store' && golpoReleasesRepoDefine != ''
    ? golpoReleasesRepoDefine
    : null;

/// The valid flavour names, for messages.
const String validFlavourNames = 'store, open';

/// Why the defines [flavour] and [releasesRepo] disagree, or null when they follow the rule. The same rule as
/// [golpoFlavourDefinesAgree], as a function so every combination can be
/// tested and named in a message.
String? flavourDefinesProblem({
  required String flavour,
  required String releasesRepo,
}) {
  switch (flavour) {
    case 'store':
      if (releasesRepo.isNotEmpty) {
        return 'GOLPO_FLAVOUR=store must not define GOLPO_RELEASES_REPO, '
            'which is for the open flavour only';
      }
      return null;
    case 'open' || '':
      return null;
    default:
      return 'unknown GOLPO_FLAVOUR "$flavour"; '
          'valid flavours: $validFlavourNames';
  }
}

/// Throws a [StateError] naming the inconsistency when this build's defines
/// disagree. Unreachable in practice, because such a build does not compile
/// ([golpoFlavourDefinesCheck]); `main` calls it first as a second layer.
void checkFlavourDefines() {
  final problem = flavourDefinesProblem(
    flavour: golpoFlavourDefine,
    releasesRepo: golpoReleasesRepoDefine,
  );
  if (problem != null || golpoFlavourDefinesCheck != 0) {
    throw StateError('Build flavour defines disagree: $problem');
  }
}
