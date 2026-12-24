/// The build flavour (add-open-distribution design D1, task 1.2).
///
/// Golpo builds two flavours from one codebase: `store` (App Store and Play
/// rules, store-safe mode on) and `open` (store-safe mode off). The flavour
/// is fixed when the app is compiled: everything here is a compile-time
/// constant read from build defines, so no setting, plugin, server answer or
/// deep link can change it at run time.
///
/// The defines:
/// - `GOLPO_FLAVOUR`: `store` or `open`, read here only.
/// - `GOLPO_STORE_SAFE`: read once, in `golpo_plugin_host`'s `policy.dart`
///   ([golpoStoreSafe]); this file uses that same constant, so the app and
///   the plugin host policy cannot disagree about it.
/// - `GOLPO_RELEASES_REPO`: the public releases repository (`owner/name`),
///   open flavour only; read here only.
///
/// The rule ([flavourDefinesProblem]): `store` needs `GOLPO_STORE_SAFE=true`
/// and no `GOLPO_RELEASES_REPO`; `open` needs `GOLPO_STORE_SAFE=false`; any
/// other name is refused. Until the flavoured build targets exist (task 1.3)
/// no build passes `GOLPO_FLAVOUR`: an absent (or empty) `GOLPO_FLAVOUR` is
/// treated as `open` under the same rule, which is what every unflavoured
/// build is today. Refusing an unflavoured build is the build targets' job
/// (task 1.3), which can ask [golpoFlavourNamed].
///
/// A build whose defines break the rule does not compile:
/// [golpoFlavourDefinesCheck] then divides by zero during constant
/// evaluation, in every build mode (an `assert` would vanish from release
/// builds). [checkFlavourDefines], called first in `main`, repeats the check
/// at run time with a readable message.
library;

import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;

/// The two build flavours.
enum Flavour {
  /// App Store and Play: store-safe mode on.
  store(storeSafe: true),

  /// Open distribution (GitHub Releases, AltStore): store-safe mode off.
  open(storeSafe: false);

  const Flavour({required this.storeSafe});

  /// The store-safe setting this flavour requires.
  final bool storeSafe;
}

/// The raw `GOLPO_FLAVOUR` define; empty when the build passed none.
const String golpoFlavourDefine = String.fromEnvironment('GOLPO_FLAVOUR');

/// The raw `GOLPO_RELEASES_REPO` define; empty when the build passed none.
const String golpoReleasesRepoDefine = String.fromEnvironment(
  'GOLPO_RELEASES_REPO',
);

/// Whether the build named its flavour. False only for the unflavoured
/// builds that exist until task 1.3; such a build is [Flavour.open].
const bool golpoFlavourNamed = golpoFlavourDefine != '';

/// Whether the defines follow the rule of this library's comment. Keep it
/// equal to `flavourDefinesProblem(...) == null` (the tests check both).
const bool golpoFlavourDefinesAgree = golpoFlavourDefine == 'store'
    ? golpoStoreSafe && golpoReleasesRepoDefine == ''
    : (golpoFlavourDefine == 'open' || golpoFlavourDefine == '') &&
          !golpoStoreSafe;

/// Fails compilation when [golpoFlavourDefinesAgree] is false: constant
/// evaluation of `1 ~/ 0` is a compile error in every build mode. Its
/// message points at the line below.
const int golpoFlavourDefinesCheck = golpoFlavourDefinesAgree
    ? 0
    : 1 ~/ 0; // GOLPO_FLAVOUR / GOLPO_STORE_SAFE / GOLPO_RELEASES_REPO disagree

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

/// Why the defines [flavour], [storeSafe] and [releasesRepo] disagree, or
/// null when they follow the rule. The same rule as
/// [golpoFlavourDefinesAgree], as a function so every combination can be
/// tested and named in a message.
String? flavourDefinesProblem({
  required String flavour,
  required bool storeSafe,
  required String releasesRepo,
}) {
  switch (flavour) {
    case 'store':
      if (!storeSafe) {
        return 'GOLPO_FLAVOUR=store needs GOLPO_STORE_SAFE=true, '
            'but the build has GOLPO_STORE_SAFE=false';
      }
      if (releasesRepo.isNotEmpty) {
        return 'GOLPO_FLAVOUR=store must not define GOLPO_RELEASES_REPO, '
            'which is for the open flavour only';
      }
      return null;
    case 'open' || '':
      if (storeSafe) {
        final name = flavour.isEmpty
            ? 'a build without GOLPO_FLAVOUR (treated as open)'
            : 'GOLPO_FLAVOUR=open';
        return '$name needs GOLPO_STORE_SAFE=false, '
            'but the build has GOLPO_STORE_SAFE=true';
      }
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
    storeSafe: golpoStoreSafe,
    releasesRepo: golpoReleasesRepoDefine,
  );
  if (problem != null || golpoFlavourDefinesCheck != 0) {
    throw StateError('Build flavour defines disagree: $problem');
  }
}
