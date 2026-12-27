// The iOS download Live Activity extension (task 3.28 of
// add-search-and-downloads) as far as this host can check it: the Xcode
// project (targets, bundle id, embedding, nothing that needs an Apple
// account), both `Info.plist` files, the logo copy, and, on a Mac with
// `swiftc`, the Swift words and decisions themselves
// (`ios/RunnerTests/LiveActivity/run.sh`, no simulator). How it looks and
// behaves on an iPhone is in docs/downloads-device-checklist.md.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _extension = 'ios/GolpoDownloadsActivity';

String _read(String path) => File(path).readAsStringSync();

void main() {
  final project = _read('ios/Runner.xcodeproj/project.pbxproj');

  /// The `files` of the build phase that holds [marker].
  String phaseWith(String kind, String marker) =>
      RegExp('isa = $kind;[^}]*?files = \\(([^)]*)\\)')
          .allMatches(project)
          .map((m) => m.group(1)!)
          .firstWhere((f) => f.contains(marker));

  test('the bundle id is under the app id, with the edition suffix', () {
    final all = RegExp(
      r'PRODUCT_BUNDLE_IDENTIFIER = "(me\.nafiulis\.golpo\$[^"]*)";',
    ).allMatches(project).map((m) => m.group(1)!).toList();
    // The app's own five edition configurations have the suffix without
    // `.LiveActivity`; every other one is the extension's.
    final ids = all.where((id) => id.endsWith('.LiveActivity')).toList();
    expect(all.length - ids.length, 5, reason: 'the app, per edition');
    expect(
      ids,
      List.filled(
        8,
        r'me.nafiulis.golpo$(GOLPO_BUNDLE_ID_SUFFIX).LiveActivity',
      ),
      reason:
          'Debug, Release and Profile, Debug and Release of each edition, '
          'and Profile of the store edition',
    );
    // The three base configurations set the store values themselves; the five
    // edition configurations get them from Flutter/Store.xcconfig and
    // Flutter/Open.xcconfig (platform/ios_editions_test.dart).
    expect(
      RegExp('GOLPO_BUNDLE_ID_SUFFIX = "";').allMatches(project),
      hasLength(6),
      reason: 'Runner and extension, three base configurations each',
    );
  });

  test('the shared state, attributes, commands and intents are compiled into both targets', () {
    final app = phaseWith('PBXSourcesBuildPhase', 'AppDelegate.swift');
    final widget = phaseWith(
      'PBXSourcesBuildPhase',
      'GolpoDownloadsActivity.swift',
    );
    final shared = Directory('$_extension/Shared')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.swift'))
        .toList();
    expect(shared, hasLength(4));
    for (final name in shared) {
      expect(app, contains('/* $name in Sources */'), reason: name);
      expect(widget, contains('/* $name in Sources */'), reason: name);
    }
    expect(widget, contains('/* DownloadActivityText.swift in Sources */'));
    // The presentation rules (task 3.31) are drawn by the extension and also
    // used by the app, which opens the island for a finished title.
    for (final name in [
      'DownloadActivityPresentation.swift',
      'DownloadActivityText.swift',
    ]) {
      expect(app, contains('/* $name in Sources */'), reason: name);
      expect(widget, contains('/* $name in Sources */'), reason: name);
    }
  });

  test('the extension is embedded, before Flutter thins the app', () {
    expect(
      phaseWith('PBXCopyFilesBuildPhase', '.appex'),
      contains('GolpoDownloadsActivity.appex'),
    );
    final phases = RegExp(r'buildPhases = \(([^)]*)\)')
        .allMatches(project)
        .map((m) => m.group(1)!)
        .firstWhere((p) => p.contains('Thin Binary'));
    expect(
      phases.indexOf('Embed Foundation Extensions'),
      allOf(isNonNegative, lessThan(phases.indexOf('Thin Binary'))),
      reason: 'after "Thin Binary" Xcode reports a dependency cycle',
    );
  });

  test('nothing needs an Apple account: no team, profile or entitlement', () {
    for (final key in [
      'DEVELOPMENT_TEAM',
      'PROVISIONING_PROFILE',
      'CODE_SIGN_ENTITLEMENTS',
      'SystemCapabilities',
    ]) {
      expect(project, isNot(contains(key)));
    }
    final files = Directory('ios')
        .listSync(recursive: true, followLinks: false);
    expect(files.where((f) => f.path.endsWith('.entitlements')), isEmpty);
  });

  test('Info.plist: the app supports Live Activities, no push updates', () {
    final app = _read('ios/Runner/Info.plist');
    expect(
      app,
      matches(RegExp(r'<key>NSSupportsLiveActivities</key>\s*<true/>')),
    );
    expect(app, isNot(contains('NSSupportsLiveActivitiesFrequentUpdates')));
    final widget = _read('$_extension/Info.plist');
    expect(widget, contains('com.apple.widgetkit-extension'));
    // The App Store refuses an extension whose version is not the app's.
    expect(widget, contains(r'$(FLUTTER_BUILD_NAME)'));
    expect(widget, contains(r'$(FLUTTER_BUILD_NUMBER)'));
  });

  test('the extension has the logo of docs/brand', () {
    expect(
      _read('$_extension/Assets.xcassets/GolpoMark.imageset/logo.svg'),
      _read('../docs/brand/logo.svg'),
    );
  });

  test(
    'the Swift words, percent and availability checks pass (Mac with swiftc)',
    () async {
      final result = await Process.run('bash', [
        'ios/RunnerTests/LiveActivity/run.sh',
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('live activity: PASS'));
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: !Platform.isMacOS || !_hasSwiftc()
        ? 'needs macOS with swiftc'
        : false,
  );
}

bool _hasSwiftc() {
  try {
    return Process.runSync('which', ['swiftc']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
